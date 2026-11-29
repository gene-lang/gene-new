# Overview

`genex/crypto` verifies RS256 signatures and OIDC ID tokens, and encodes
base64url. It checks only; it never signs.

Add the dependency to the consumer's `package.gene`, then import from the
library entry:

```gene
{^dependencies {^crypto (dep "genex/crypto" "0.1.0" ^path "<relative path to the package>")}}
```

```gene
(import verify_id_token verify_rs256 encode_url decode_url CryptoError ^from "." ^pkg "crypto")
```

`crypto/verify_id_token` takes the token, a JWKS map you fetched from your
trusted issuer, the expected issuer, audience and nonce, and the current time
in Unix seconds. It returns the verified claims:

```gene
(let claims (verify_id_token token jwks "https://issuer.example" "client" "nonce" now))
claims/sub   # "subject"
```

Pass `^access_token` when the token has an `at_hash`; pass
`^require_nonce false` for a refresh response, whose nonce may be absent (a
present nonce must still match). Choosing the account and scopes to grant is
still the caller's job.

`crypto/verify_rs256` takes the public modulus, exponent, message and
signature as bytes (unsigned, network order) and returns a Bool. Keys must be
2048–8192 bits and messages at most 1 MiB; anything out of bounds or invalid
returns `false`. `crypto/encode_url` returns unpadded base64url text for
bytes, and `crypto/decode_url` returns the bytes:

```gene
(encode_url ($binary/from_str "hi?>"))   # "aGk_Pg"
```

## Errors and limits

- `crypto/CryptoError` is raised by `crypto/decode_url` (padding, noncanonical text,
  or more than 1 MiB) and by `crypto/verify_id_token`, whose message is generic so
  no token content leaks.
- `crypto/verify_id_token` accepts only RS256, one JWKS key matching the header
  `kid`, and 5 seconds of clock skew; tokens over 128 KiB are refused.
- The native adapter needs OpenSSL 3 (>= 3.0.0, < 4) as a system library.
