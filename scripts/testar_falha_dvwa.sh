#!/bin/bash
JAR=/tmp/j2.txt
rm -f "$JAR"
curl -s -c "$JAR" http://alvo-dvwa/login.php -o /tmp/l2.html
TOKEN=$(grep -oP "user_token' value='\K[0-9a-f]+" /tmp/l2.html)
echo "token=$TOKEN"
curl -s -L -b "$JAR" -c "$JAR" -d "username=admin&password=senha-errada&Login=Login&user_token=$TOKEN" http://alvo-dvwa/login.php -o /tmp/r2.html
echo "linhas=$(wc -l < /tmp/r2.html)"
grep -io "login failed" /tmp/r2.html
echo "--- reusando o MESMO token da primeira tentativa, na mesma sessao ---"
curl -s -L -b "$JAR" -c "$JAR" -d "username=admin&password=outra-errada&Login=Login&user_token=$TOKEN" http://alvo-dvwa/login.php -o /tmp/r3.html
echo "linhas=$(wc -l < /tmp/r3.html)"
grep -io "login failed\|CSRF" /tmp/r3.html
