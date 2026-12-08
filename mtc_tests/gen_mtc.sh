# To build the demo tool.
#cd ~/TMP/mtc-demo && (cd src/demo && go build -o ../../demo .)
OSSL="$HOME/openssl_MTC/util/wrap.pl $HOME/openssl_MTC/apps/openssl"
$OSSL genpkey -algorithm ML-DSA-44 -out leaf-key.pem
PUB=$($OSSL pkey -in leaf-key.pem -pubout -outform DER | base64 -w0)
cat > my.json <<EOF
{
  "Version": "plants-06", "ID": "32473.1", "LogNumber": 1,
  "Cosigners": [ { "CosignerID": "32473.1", "SignatureAlgorithm": "mldsa44",
    "PrivateKey": "MDQCAQAwCwYJYIZIAWUDBAMRBCKAIAABAgMEBQYHCAkKCwwNDg8QERITFBUWFxgZGhscHR4f" } ],
  "CACert": { "NotBefore": "2020-01-01T00:00:00Z", "NotAfter": "2030-12-31T23:59:59Z",
    "IsCA": true, "KeyUsage": ["CertSign"],
    "MinSerial": {"Log": 1, "Index": 0}, "MaxSerial": {"Log": 5, "Index": 281474976710655} },
  "Entries": [ {
    "PublicKey": "$PUB",
    "NotBefore": "2020-01-01T00:00:00Z", "NotAfter": "2030-12-31T23:59:59Z",
    "DNSNames": ["localhost"], "KeyUsage": ["DigitalSignature"], "ExtKeyUsage": ["ServerAuth"],
    "Checkpoints": ["standalone", "landmark"],
    "Certificates": [ { "Checkpoint": "standalone", "Cosigners": ["32473.1"] },
                      { "Checkpoint": "landmark" } ] } ]
}
EOF
rm -rf out
$HOME/TMP/mtc-demo/demo generate -config my.json -out out
$HOME/TMP/mtc-demo/demo verify -version plants-06 -ca-cert out/ca_cert.pem out/cert_0_0.pem
