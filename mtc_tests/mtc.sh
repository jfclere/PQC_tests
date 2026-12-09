# Cleanup
sudo rm -f jfclere.myddns.me-*
# Create the key/cert using mldsa65
openssl req \
    -newkey mldsa65 \
    -keyout jfclere.myddns.me-mldsa-65.key \
    -subj "/CN=jfclere.myddns.me/C=CH/ST=Neuchatel/L=Neuchatel/O=test CA" \
    -addext subjectAltName=DNS:jfclere.myddns.me \
    -nodes \
    -out jfclere.myddns.me-mldsa-65.csr

# get https://acme.mtc.digicert.dev do the magic.
sudo certbot certonly  --standalone \
  --server https://acme.mtc.digicert.dev/directory \
  -m jfclere@gmail.com --agree-tos \
  -d jfclere.myddns.me \
  --csr jfclere.myddns.me-mldsa-65.csr --issuance-timeout 600 \
  --cert-path ./jfclere.myddns.me-mtc.cert.pem --chain-path ./jfclere.myddns.me-mtc.ca.pem --fullchain-path ./jfclere.myddns.me-mtc.fullchain.pem

# Use a custom openssl from github
OSSL="$HOME/openssl/util/wrap.pl $HOME/openssl/apps/openssl"
# arrange the mtc-tai.pem
$OSSL x509 -in jfclere.myddns.me-mtc.cert.pem -noout -issuer
oid=`$OSSL x509 -in jfclere.myddns.me-mtc.cert.pem -noout -issuer | awk -F "#" ' { print $2 } '`
echo $oid
OID=`echo $oid | awk -f tai2oid.awk`
echo $OID
$OSSL generate_tai_chain -chain jfclere.myddns.me-mtc.cert.pem -oid $OID -out jfclere.myddns.me-mtc-tai.pem
