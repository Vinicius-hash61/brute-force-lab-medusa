# Laboratório de força bruta com Medusa (desafio DIO)

Laboratório de ataques de força bruta em três serviços — FTP, formulário web (DVWA) e SMB — com Kali Linux, Medusa, Hydra e um pouco de script próprio, em um ambiente isolado e controlado.

## Por que Docker em vez de VirtualBox

O desafio pede duas VMs no VirtualBox (Kali Linux e Metasploitable 2) em rede host-only. Nesta máquina não havia o VirtualBox instalado, e instalá-lo exige permissão de administrador do Windows que eu não tinha disponível no momento. Adaptei para um ambiente equivalente com **Docker dentro do WSL2**: os mesmos papéis (um atacante Kali, alvos vulneráveis), a mesma ideia de rede isolada (uma rede Docker própria, sem exposição para fora), e os mesmos três cenários do desafio (FTP, DVWA, SMB), só que com contêineres no lugar de VMs completas.

## Ambiente

| Papel | Como foi montado | Endereço na rede do laboratório |
|---|---|---|
| Atacante | Imagem `kalilinux/kali-rolling` + Medusa, Hydra, Nmap, enum4linux, smbclient | `kali` |
| Alvo FTP | `debian:stable-slim` + vsftpd, usuário `msfadmin:msfadmin` (as mesmas credenciais clássicas do Metasploitable 2) | `alvo-ftp` |
| Alvo web | `vulnerables/web-dvwa` (Damn Vulnerable Web Application), nível de segurança **low** | `alvo-dvwa` |
| Alvo SMB | `dperson/samba`, três usuários com senhas fracas | `alvo-smb` |

Tudo em uma rede Docker própria (`lab-net`), sem porta publicada no host: só os contêineres entre si se enxergam.

### Como subir

```bash
cd dockerfiles && docker compose -f ../docker-compose.yml build
docker compose up -d
docker cp ../wordlists kali:/lab/wordlists
docker cp ../scripts kali:/lab/scripts
```

As wordlists usadas estão em [`wordlists/usuarios.txt`](wordlists/usuarios.txt), [`wordlists/usuarios_smb.txt`](wordlists/usuarios_smb.txt) e [`wordlists/senhas.txt`](wordlists/senhas.txt): listas pequenas e propositais, feitas para este laboratório, não uma wordlist real de ataque.

## Reconhecimento

```bash
nmap -sV -T4 -p21,80,139,445 alvo-ftp alvo-dvwa alvo-smb
```

Resultado em [`evidencias/01_nmap_descoberta.txt`](evidencias/01_nmap_descoberta.txt): FTP (vsftpd 3.0.5), HTTP (Apache 2.4.25) e SMB (Samba 4) identificados e confirmados.

## Cenário 1 — Força bruta em FTP

```bash
medusa -h alvo-ftp -U wordlists/usuarios.txt -P wordlists/senhas.txt -M ftp -t 4
```

**Resultado:** `msfadmin:msfadmin` encontrado em segundos ([evidência](evidencias/02_medusa_ftp.txt)). São as mesmas credenciais padrão do Metasploitable 2 original — por isso o usuário do alvo tem esse nome.

**Mitigação:** trocar a senha padrão, limitar tentativas (`fail2ban`), restringir por IP ou desligar o FTP sem criptografia e usar SFTP.

## Cenário 2 — Automação de tentativas no DVWA

Primeira tentativa, com o módulo `http` do Medusa (errado) deu falso positivo em todas as senhas ([evidência](evidencias/03_primeira_tentativa_medusa_dvwa_erro.txt)): esse módulo só testa autenticação HTTP Basic/Digest, não formulário.

Corrigindo para o módulo certo, `web-form`:

```bash
medusa -M web-form -h alvo-dvwa \
  -m FORM:"/login.php" \
  -m FORM-DATA:"post?username=&password=&Login=Login" \
  -U wordlists/usuarios.txt -P wordlists/senhas.txt
```

Esse também falha, mas por um motivo diferente e mais interessante: o DVWA usa um **token anti-CSRF** (`user_token`) que muda a cada envio do formulário, com sucesso ou falha. O Medusa manda sempre o mesmo valor fixo de token, então a partir da segunda tentativa toda resposta vem "CSRF token is incorrect", antes mesmo de checar usuário e senha. Comprovado em [`evidencias/04_csrf_token_dvwa.txt`](evidencias/04_csrf_token_dvwa.txt): a mesma senha errada dá "Login failed" na primeira vez e "CSRF" na segunda, reaproveitando o token. O Hydra, com `http-post-form`, tem a mesma limitação.

**Saída:** escrevi [`scripts/bruteforce_dvwa.sh`](scripts/bruteforce_dvwa.sh), que busca um token novo antes de cada tentativa (uma requisição GET a mais por senha testada). Script, não o binário do Medusa — mas reaproveita a mesma lógica de tentar usuário × senha de uma wordlist.

**Resultado:** `admin:password`, a credencial padrão do próprio DVWA ([evidência](evidencias/05_bruteforce_dvwa.txt)).

**Mitigação:** bloqueio após N tentativas por IP ou por conta, CAPTCHA, 2FA, e notar que um token anti-CSRF que se mantém difícil de prever ajuda contra automação ingênua, mas não substitui um limite de tentativas.

## Cenário 3 — Password spraying e enumeração em SMB

```bash
smbclient -L //alvo-smb/ -N                    # compartilhamentos, sem autenticação
enum4linux -U alvo-smb                         # usuários, por sessão nula
```

**Resultado:** três contas enumeradas sem credencial nenhuma — `ana`, `admin`, `carlos` ([evidência](evidencias/07_enum4linux_usuarios.txt)) — a partir de uma sessão anônima que o servidor permite (`Server alvo-smb allows sessions using username '', password ''`).

Com os usuários em mãos, password spraying (uma senha de cada vez, para todos os usuários, evitando bloqueio de conta):

```bash
medusa -h alvo-smb -U wordlists/usuarios_smb.txt -P wordlists/senhas.txt -M smbnt -t 2
hydra -L wordlists/usuarios_smb.txt -P wordlists/senhas.txt smb2://alvo-smb
```

Os dois erraram, de formas diferentes: o módulo `smbnt` do Medusa não fala o protocolo SMB2/3 deste Samba (avisa "Unknown security mode request" e reporta toda tentativa como sucesso, com um código de erro — [evidência](evidencias/08_medusa_smb_falso_positivo.txt)); o módulo `smb2` do Hydra fez o próprio teste de sanidade (uma senha aleatória, antes de começar), recebeu sucesso nesse teste também e avisou "might accept any credential", reportando 28 das 30 senhas como válidas ([evidência](evidencias/09_hydra_smb2_falso_positivo.txt)). Testei na mão com `smbclient` e uma senha errada falha do jeito certo (`NT_STATUS_LOGON_FAILURE`), então o problema é dos dois módulos de SMB contra esta versão do Samba, não do servidor.

**Saída:** [`scripts/spray_smb.sh`](scripts/spray_smb.sh), usando `smbclient` para testar cada combinação (lista um compartilhamento; sucesso ou `NT_STATUS_LOGON_FAILURE`).

**Resultado:** `ana:ana123`, `admin:senha`, `carlos:123456` ([evidência](evidencias/10_spray_smb.txt)).

**Mitigação:** desligar a sessão nula (`restrict anonymous`/sem usuário vazio no Samba), política de senha e bloqueio de conta, e monitorar várias tentativas de login na mesma janela de tempo vindas do mesmo IP.

## O que aprendi

- **Ferramenta de brute force não é uma caixa mágica.** Duas das três tentativas "prontas" (Medusa no DVWA e no SMB, Hydra no SMB) erraram, não porque a senha estava errada, mas porque o módulo não é compatível com o alvo (protocolo mais novo) ou porque o alvo tem uma proteção que o módulo não contorna (token CSRF). Entender o protocolo por trás da ferramenta importa mais do que decorar o comando.
- **Falso positivo é pior que falha.** O Hydra ao menos avisou ("might accept any credential"); o Medusa não, e só a comparação com um teste manual (`smbclient`) revelou o problema.
- **Sessão anônima vaza muita coisa.** Sem credencial nenhuma, dava para listar compartilhamentos e enumerar três contas reais do servidor — a enumeração, sozinha, já reduziu bastante o espaço de busca da senha.
- **As três senhas fracas, nos três serviços, vieram de listas pequenas e óbvias.** Isso não é força bruta "poderosa"; é o que uma senha fraca, sozinha, já perde.

## Limites

Laboratório com Docker, sem volume de persistência: toda vez que um contêiner é recriado, o estado dele (banco do DVWA, por exemplo) volta ao zero — documentado aqui porque me confundiu durante os testes. As wordlists são pequenas, de propósito. Os alvos são simplificados (não é o Metasploitable 2 original), então os números daqui não comparam com relatos feitos na VM oficial — o que importa é o processo, igual ao original.
