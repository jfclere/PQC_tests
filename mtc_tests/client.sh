# the test is using the cert/key from let's encrypt and acme.mtc.digicert.dev
# mod_md has been use to togother before with openssl mtc so I copied
# the stuff from a running server to my localhost for testing.
# the server has the following:
# jfclere@openmtc:~/APACHE$ sudo ls -lt /home/jfclere/APACHE/md/domains/jfclere.myddns.me/
#total 88
#-rw-------. 1 root root   803 Dec 15 16:31 md.json
#-rw-------. 1 root root  1704 Dec 15 16:31 privkey.pem
#-rw-------. 1 root root  5675 Dec 15 16:30 pubcert.pem
#-rw-------. 1 root root 16398 Dec 15 14:04 mtc-pubcert.mldsa65.pem
#-rw-------. 1 root root 20800 Dec 15 13:23 job.json
#-rw-------. 1 root root 18650 Dec 15 13:23 pubcert.mldsa65.pem
#-rw-------. 1 root root  5604 Dec 15 13:23 privkey.mldsa65.pem
#
# the test httpd is in running $HOME/APACHE and openssl is compiled in $HOME/openssl_MTC
#
OSSL="$HOME/openssl_MTC/util/wrap.pl $HOME/openssl_MTC/apps/openssl"
# show the trust anchor
$OSSL x509 -in $HOME/APACHE/conf/pubcert.mldsa65.pem -noout -issuer
# read the user we have in the chain
awk '/BEGIN CERTIFICATE/{n++} n==2' \
 $HOME/APACHE/conf/pubcert.mldsa65.pem > digicert-mtc-ca.pem
# get a client connection.
$OSSL s_client -connect localhost:4444 \
        -mtc_cas digicert-mtc-ca.pem </dev/null 2>&1 | grep -E "^issuer|Verify"
# use curl to get the RSA classical stuff
curl -k -v https://localhost:4444/
