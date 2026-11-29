# Overview

`genex/tls` gives `net/http` direct HTTPS: nonblocking TLS served by a native
OpenSSL 3 adapter, with optional required client certificates. You declare the
package; the HTTP server loads its native binary.

Declare it in the application's `package.gene` under the alias `tls`:

```gene
{^dependencies {^tls (dep "genex/tls" "0.1.0" ^path "<relative path to the package>")}}
```

Then pass `^tls` to `listen`:

```gene
(import $net/http/[listen serve text])
(let server (listen ^host "127.0.0.1" ^port 8443
  ^tls {^cert_file "server.crt" ^key_file "server.key"}))
(serve server (fn [req] (text "secure")))
```

`^tls` takes a map with `cert_file` and `key_file` (paths, relative to the
launch directory), and optionally `client_ca_file` and `client_auth`
(`"none"` or `"required"`; `"required"` needs `client_ca_file`). Any other key,
a missing or empty path, or a repeated `^tls` raises `HttpError`.

The server's `reload_tls` message takes the same map and returns a task. The
adapter builds a replacement context before swapping it, and open connections
keep the old one until they close. It raises `HttpError` when the server has no
live TLS listener; a certificate or key that fails to load fails the task.

The package's own Gene function, `tls/adapter_abi`, checks that the native
adapter loads. It returns the ABI number:

```gene
(import adapter_abi ^from "." ^pkg "tls")
(adapter_abi)   # 1
```

## Limits

- Contexts require TLS 1.2 or newer and negotiate TLS 1.3 where supported.
- The adapter validates certificate, key, client CA and policy before it
  publishes a context, and runs at most 16 reload jobs at a time.
- Needs OpenSSL >= 3.0.0, < 4 as a system library, on arm64-macosx or
  amd64-linux.
