# Testing httpd with Merkle Tree Certificates (MTC)

This directory sets up an Apache httpd (mod_ssl) test server that serves a
Merkle Tree Certificate (draft-ietf-plants-merkle-tree-certs, plants-06)
through the `SSLTAIChainFile` / `SSLTAIKeyFile` directives. It uses
`openssl s_client` from the MTC OpenSSL branch as the client.

No browser can do this test. A client only receives the MTC if it asks for
the CA's trust anchor ID in the TLS 1.3 `trust_anchors` extension, and it
can only verify it if it trusts the MTC CA. Today only `s_client` from the
MTC branch does both.

## Components

| What | Where |
|------|-------|
| OpenSSL with MTC support | source `https://github.com/openssl/openssl.git` (branch `feature/merkle-tree-certificates`), installed in `~/OPENSSL-MTC` |
| httpd with `SSLTAIChainFile` / `SSLTAIKeyFile` | source `https://github.com/jfclere/httpd-asf.git` (branch `openssl_mtc` built against `~/OPENSSL-MTC` installed in ~/APACHE  |
| MTC test CA ("demo" tool) | `~/TMP/mtc-demo/demo`, built from `demo/` in https://github.com/ietf-plants-wg/merkle-tree-certs |
| MTC test script | source `https://github.com/jfclere/PQC_tests.git` |

In the commands below:

```sh
OSSL="$HOME/openssl_MTC/util/wrap.pl $HOME/openssl_MTC/apps/openssl"
```

## 1. Build the demo tool (once)

```sh
git clone https://github.com/ietf-plants-wg/merkle-tree-certs ~/TMP/mtc-demo/src
cd ~/TMP/mtc-demo/src/demo && go build -o ../../demo .
```

Build from the `demo/` directory. A build from the repository root gives a
different tool, which needs a real tiled CT log and fails with "no log
supplied". `main` defaults to plants-07, but it still generates plants-06,
the version the OpenSSL branch implements, when the config says
`"Version": "plants-06"`.

## 2. Generate the MTC CA, the leaf key and the certificates

```sh
cd ~/PQC_tests/mtc_tests

# The server's own key: the demo only needs its public half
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

~/TMP/mtc-demo/demo generate -config my.json -out out
~/TMP/mtc-demo/demo verify -version plants-06 -ca-cert out/ca_cert.pem out/cert_0_0.pem
```

To change the host name, edit `DNSNames`. The CA cosigner key is the
demo's published test key. Never use it for anything but testing.

### Output (`out/`)

| File | Contents | Used by |
|------|----------|---------|
| `ca_cert.pem` | MTC CA certificate (ID `32473.1`, ML-DSA-44, unsigned) | client: `-mtc_cas` |
| `cert_0_0.pem` | `CERTIFICATE PROPERTIES` block (trust anchor ID `32473.1`) and a **standalone** MTC leaf, cosigned by the CA | httpd: `SSLTAIChainFile` |
| `cert_0_1.pem` | Same, but a **landmark-relative** (signatureless) leaf, trust anchor ID `32473.1.1.1.1` | see "Landmark certificates" below |
| `tile/`, `checkpoint` | The issuance log in tlog-tiles format | not needed for TLS |
| `../leaf-key.pem` | ML-DSA-44 private key of the leaf | httpd: `SSLTAIKeyFile` |

File names are `cert_<log index>_<certificate number>.pem`. Since plants-04
the log starts at index 0, with no null entry.

The CA key and ID are the same as in `~/openssl_MTC/test/mtc/`, but the
generated `ca_cert.pem` is **not** byte-identical to `test/mtc/mtc-ca-cert.pem`.
Always use the `out/ca_cert.pem` produced with your certificates.

### Inspecting the files

```sh
$OSSL x509 -in out/cert_0_0.pem -noout -text   # skips the CERTIFICATE PROPERTIES block
$OSSL pkey -in leaf-key.pem -noout -text_pub
~/TMP/mtc-demo/demo print-proof out/cert_0_0.pem
```

## 3. Optional: check the certificate with openssl s_server

Before you involve httpd:

```sh
OSSL="$HOME/openssl_MTC/util/wrap.pl $HOME/openssl_MTC/apps/openssl"
$OSSL s_server -accept 14433 -naccept 1 -tls1_3 \
  -cert ~/openssl_MTC/test/certs/servercert.pem -key ~/openssl_MTC/test/certs/serverkey.pem \
  -tai_chains out/cert_0_0.pem -tai_keys leaf-key.pem &
echo Q | $OSSL s_client -connect localhost:14433 -tls1_3 -mtc_cas out/ca_cert.pem \
  -no-CAfile -no-CApath -no-CAstore -verify_hostname localhost | grep 'Verify return'
```

You should see `Verify return code: 0 (ok)`.

## 4. Configure httpd

The two directives are only available when httpd's mod_ssl is built against
an OpenSSL that defines `TLSEXT_TYPE_trust_anchors` (the MTC branch).
Otherwise httpd reports them as unknown directives.

```apache
Listen 4444
<VirtualHost *:4444>
    ServerName localhost
    SSLEngine on
    SSLProtocol TLSv1.3

    # Fallback certificate, still required. Sent to clients that don't
    # request the MTC CA's trust anchor.
    SSLCertificateFile    /home/jfclere/openssl_MTC/test/certs/servercert.pem
    SSLCertificateKeyFile /home/jfclere/openssl_MTC/test/certs/serverkey.pem

    # MTC credential: sent only when the client requests trust anchor 32473.1
    SSLTAIChainFile /home/jfclere/PQC_tests/mtc_tests/out/cert_0_0.pem
    SSLTAIKeyFile   /home/jfclere/PQC_tests/mtc_tests/leaf-key.pem

    LogLevel ssl:info
</VirtualHost>
```

How the directives work:

- **`SSLTAIChainFile`**: one or more chains, each a `CERTIFICATE PROPERTIES`
  block followed by its certificates, leaf first. Each chain is served only
  to a client that requests its trust anchor. When several match, the first
  one in the file wins. On TLS 1.3 only.
- **`SSLTAIKeyFile`**: PEM private keys for those chains, matched by public
  key. It's optional if the keys are in the chain file. Encrypted keys are
  rejected (no pass phrase support).
- **`SSLCertificateFile`**: still required. httpd refuses to start without
  it, and it is what every other client gets.

Check the configuration and start httpd:

```sh
~/APACHE/bin/apachectl -t
~/APACHE/bin/apachectl start
grep 'trust anchor credential' ~/APACHE/logs/error_log
# ... 1 trust anchor credential(s) for localhost:8443 configured from .../out/cert_0_0.pem
# (logged at info level, so needs "LogLevel ssl:info" or higher)
```

## 5. Test

**MTC client.** It requests trust anchor `32473.1` and trusts only the MTC CA:

```sh
OSSL="$HOME/openssl_MTC/util/wrap.pl $HOME/openssl_MTC/apps/openssl"
$OSSL s_client -connect localhost:4444 -tls1_3 \
  -mtc_cas out/ca_cert.pem -no-CAfile -no-CApath -no-CAstore \
  -verify_hostname localhost
```

Expected result:

- `Verify return code: 0 (ok)`.
- The peer certificate is the ML-DSA-44 MTC leaf for `localhost`, with
  signature algorithm `MTC proof`.

For an HTTP request through the same connection
```
OSSL="$HOME/openssl_MTC/util/wrap.pl $HOME/openssl_MTC/apps/openssl"
printf 'GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n' | \
$OSSL s_client -connect localhost:4444 -tls1_3 \
  -mtc_cas out/ca_cert.pem -no-CAfile -no-CApath -no-CAstore \
  -verify_hostname localhost -ign_eof
```

**Plain client (negative test).** It doesn't request the trust anchor, so it
gets the RSA fallback:

```sh
OSSL="$HOME/openssl_MTC/util/wrap.pl $HOME/openssl_MTC/apps/openssl"
printf 'GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n' | \
$OSSL s_client -connect localhost:4444 -tls1_3 \
  -CAfile ~/openssl_MTC/test/certs/rootcert.pem | grep -E 'subject=|Verify return'
```

**Wrong CA (negative test).** An MTC client that trusts a different CA
doesn't request `32473.1`, so it also gets the fallback, and that fails to
verify because no X.509 roots are trusted.

## Landmark certificates

`out/cert_0_1.pem` is landmark-relative. A client can only verify it if it
already knows the landmark subtree hash, which `demo generate` prints at the
end ("Landmark 1 at tree size ...", "Landmark subtree [a, b) with hash ...").
To test it:

1. Serve it: put `out/cert_0_1.pem` in `SSLTAIChainFile`, alone or after
   `cert_0_0.pem`. The file order sets the preference.
2. Give the client the landmark files, using the format in
   `openssl-s_client(1)` (see the `test/mtc/mtc-landmark-*-landmarks.txt`
   and `*-subtrees.txt` examples), with
   `-mtc_landmarks 32473.1:1:landmarks.txt -mtc_subtrees subtrees.txt`.
   The demo doesn't write these files, so build them by hand from its output.

## Real certificates from the DigiCert sandbox

The steps above use our own demo CA. The DigiCert Labs MTC sandbox
(https://sandbox.mtc.digicert.dev/) is an experimental public ACME CA that
issues real MTCs for a domain you control. They're in Chrome's MTC test root
store. This setup has been tested end to end: httpd served the sandbox MTC,
and `s_client -mtc_cas` returned `Verify return code: 0 (ok)`.

### Requirements

- A public DNS name pointing at a **public** IP of the machine (private and
  loopback addresses are refused).
- Inbound TCP port 80 reachable for the HTTP-01 challenge. That's the only
  challenge type: no DNS-01 and no wildcards.
- certbot 2.6+ or lego v4 as the ACME client.
- Certificates last **about 7 days**, so renewal has to be automated.

### 1. Key and CSR (bring your own key)

Use your own key and CSR (DigiCert's "Option C") for ML-DSA, or to control
the key file yourself:

```sh
NAME=www.example.com                    # your public host name
$OSSL req -newkey mldsa65 -nodes -keyout $NAME-mtc.key \
  -subj "/CN=$NAME" -addext "subjectAltName=DNS:$NAME" -out $NAME-mtc.csr
```

This creates the key and the CSR together, so they always match. `-nodes`
keeps the key unencrypted, which `SSLTAIKeyFile` requires (it has no pass
phrase support). The sandbox ignores the subject and issues the certificate
with an empty subject, using only the subjectAltName. The CSR key must not
be the ACME account key.

### 2. Request the certificate

```sh
sudo certbot certonly --standalone \
  --server https://acme.mtc.digicert.dev/directory \
  -m you@example.com --agree-tos \
  --csr $NAME-mtc.csr --issuance-timeout 600
```

Issuance waits for the next log checkpoint, which usually takes 2 to 5
minutes, hence the timeout. With `--csr`, certbot does **not** use
`/etc/letsencrypt/live/`. It writes to the current directory:

| File | What it is | Use |
|------|------------|-----|
| `0000_cert.pem` | Standalone MTC (empty subject, names in subjectAltName) | input to `generate_tai_chain`, then `SSLTAIChainFile` |
| `0000_chain.pem` | DigiCert's MTC CA certificate (unsigned) | client `-mtc_cas`. **Never serve it.** |
| `0000_fullchain.pem` | Both | don't use |

Each new run writes `0001_…`, `0002_…` and so on. Keep each certificate with
the key whose CSR it was issued for.

### 3. Add the CERTIFICATE PROPERTIES block

The sandbox certificate has no `CERTIFICATE PROPERTIES` block, and
`SSLTAIChainFile` needs one. The trust anchor ID is the certificate's issuer:

```sh
$OSSL x509 -in 0000_cert.pem -noout -issuer
# issuer=id-rdna-trustAnchorID=#0D08839A648C9B2D0201
$OSSL x509 -in 0000_cert.pem -noout -issuer | sed 's/.*=#//' | awk -f tai2oid.awk
# 52580.200109.2.1

$OSSL generate_tai_chain -chain 0000_cert.pem -oid 52580.200109.2.1 -out $NAME-mtc-tai.pem
```

`tai2oid.awk` (in this directory) converts the hex relative OID, with or
without the `0D <len>` DER header, into dotted decimal.

### 4. Check that the key matches

```sh
$OSSL x509 -in $NAME-mtc-tai.pem -noout -pubkey | $OSSL pkey -pubin -outform DER | sha256sum
$OSSL pkey -in $NAME-mtc.key -pubout -outform DER | sha256sum
```

The two hashes must be identical. If they differ, httpd fails with
`no matching private key`.

### 5. httpd

```apache
SSLCertificateFile    /path/to/classic.crt        # fallback, required
SSLCertificateKeyFile /path/to/classic.key
SSLTAIChainFile       /path/to/www.example.com-mtc-tai.pem
SSLTAIKeyFile         /path/to/www.example.com-mtc.key
```

### 6. Test with s_client

**Does httpd select the MTC?** Request the trust anchor without trusting
anything:

```sh
echo Q | $OSSL s_client -connect $NAME:4444 -servername $NAME -tls1_3 \
  -request-tais 52580.200109.2.1 2>&1 | \
  grep -E 'issuer=|Peer signature|Verify return|Available trust anchor' -A1
```

Expected:

- `issuer=id-rdna-trustAnchorID=#0D08839A648C9B2D0201`
- `Peer signature type: mldsa65`
- `Verify return code: 107` (no MTC CA trusted, as expected here)
- `Available trust anchor IDs: 52580.200109.2.1`

**Full verification against DigiCert's MTC CA:**

```sh
echo Q | $OSSL s_client -connect $NAME:4444 -servername $NAME -tls1_3 \
  -mtc_cas 0000_chain.pem -no-CAfile -no-CApath -no-CAstore \
  -verify_hostname $NAME 2>&1 | grep -E 'issuer=|Verify return' | head -3
```

Expected: `Verify return code: 0 (ok)`.

Both tests must use the port of the vhost that has `SSLTAIChainFile`. Any
other vhost sends its classic certificate, and you get
`Verify return code: 20`.

DigiCert's own server serves the same kind of certificate, so
`sandbox.mtc.digicert.dev:443` works as a reference with the same commands.

### 7. Chrome Canary

1. In `chrome://flags`, enable `#verify-mtcs`, `#tls-trust-anchor-ids` and
   `#test-root-store`, then relaunch.
2. In `chrome://components`, select "PKI Metadata Fastpush", then "Check for
   update", then relaunch again.
3. Open `https://www.example.com:4444/`. DevTools, Security tab, should show
   an ML-DSA signature or cosignature algorithm.

### Landmark certificate

About an hour after issuance, a smaller landmark-relative MTC is available
from `<certUrl>/landmark` (signed ACME POST-as-GET). Neither certbot nor lego
fetches it automatically. DigiCert's page has a `fetch-landmark.py` script
for lego accounts. It needs its own `generate_tai_chain` run, with the
landmark's trust anchor ID.

### Renewal

Every 5 days or so: rerun certbot with the same CSR, take the newest
`NNNN_cert.pem`, run `generate_tai_chain` again, then
`~/APACHE/bin/apachectl graceful`. Revocation, ARI and `lego renew` aren't
supported by the sandbox.

## Troubleshooting

| Symptom | Cause |
|---------|-------|
| `Invalid command 'SSLTAIChainFile'` | mod_ssl was built against an OpenSSL without trust anchor ID support |
| `Unable to load the SSLTAIChainFile chains` | No `CERTIFICATE PROPERTIES` block, no matching key in `SSLTAIKeyFile` or the chain file, or an encrypted key |
| Client gets `CN=server.example` | The client didn't request `32473.1`: missing or wrong `-mtc_cas`, or the connection isn't TLS 1.3 |
| `Verify return code: 111` | Cosigner quorum not met (`-mtc_cosigners` / `-mtc_cosigner_quorum` on the client) |
| `no log supplied, see ...log_lists.html` | You ran the repository-root binary instead of `demo/` |
| Certificates expire | The `NotAfter` dates in `my.json` (2030-12-31); otherwise use `-attime` on the client |
| `SSL Library Error: ... no matching private key` | `SSLTAIKeyFile` holds a different key than the certificate was issued for (compare the public key hashes); with certbot `--csr`, use the `NNNN_cert.pem` issued for that CSR, not an old `live/` certificate |
| `-mtc_cas` test gives `Verify return code: 20` | You connected to a vhost or port without `SSLTAIChainFile`, so you got the classic certificate |
