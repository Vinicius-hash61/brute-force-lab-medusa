#!/bin/bash
set -e
JAR=/tmp/dvwa_cookies.txt
rm -f "$JAR"
echo "1) criando o banco do DVWA (primeiro uso)"
curl -s -c "$JAR" http://alvo-dvwa/setup.php -o /tmp/setup.html
TOKEN_SETUP=$(grep -oP "user_token' value='\K[0-9a-f]+" /tmp/setup.html)
curl -s -b "$JAR" -c "$JAR" -d "create_db=Create+%2F+Reset+Database&user_token=$TOKEN_SETUP" http://alvo-dvwa/setup.php -o /tmp/pos_setup.html
grep -o "Setup successful" /tmp/pos_setup.html || echo "AVISO: nao encontrei a mensagem de sucesso"
echo "2) pegando token da pagina de login (sessao nova, pos-setup)"
curl -s -b "$JAR" -c "$JAR" http://alvo-dvwa/login.php -o /tmp/login.html
TOKEN=$(grep -oP "user_token' value='\K[0-9a-f]+" /tmp/login.html)
echo "token=$TOKEN"
echo "2b) logando como admin/password (credencial padrao do DVWA)"
curl -s -b "$JAR" -c "$JAR" -d "username=admin&password=password&Login=Login&user_token=$TOKEN" http://alvo-dvwa/login.php -o /tmp/pos_login.html -L
echo "3) pegando token da pagina de seguranca"
curl -s -b "$JAR" -c "$JAR" http://alvo-dvwa/security.php -o /tmp/security.html
TOKEN2=$(grep -oP "user_token' value='\K[0-9a-f]+" /tmp/security.html)
echo "token2=$TOKEN2"
echo "4) definindo nivel de seguranca = low"
curl -s -b "$JAR" -c "$JAR" -d "security=low&seclev_submit=Submit&user_token=$TOKEN2" http://alvo-dvwa/security.php -o /tmp/pos_security.html
grep -o "Security Level is currently.*</em>" /tmp/pos_security.html || true
