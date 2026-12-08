OSSL="$HOME/openssl_MTC/util/wrap.pl $HOME/openssl_MTC/apps/openssl"
$OSSL s_client -connect localhost:4444 -tls1_3 -mtc_cas out/ca_cert.pem \
    -no-CAfile -no-CApath -no-CAstore -verify_hostname localhost
