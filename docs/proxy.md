# Host proxy (GOST)

Compose runs GOST as a separate non-root service from the same
`opencode-tools:local` image. It restarts independently and needs no state
volume. Its default HTTP/SOCKS5 proxy is published on host loopback at port 1080.

## Settings

Optional values in `.env`:

```dotenv
GOST_HOST_PORT=1080
GOST_LISTEN=auto://0.0.0.0:1080
GOST_LOGGER_LEVEL=info
# GOST_FORWARD=socks5://upstream.example:1080
# GOST_LISTEN=auto://username:password@0.0.0.0:1080
```

Keep the guest listener at `0.0.0.0:1080`; `GOST_HOST_PORT` changes only the
host port. Other Compose services can use `gost:1080`. Other local users can
use an unauthenticated proxy. If you add authentication, URL-encode special
characters. Plain proxy protocols don't encrypt credentials, which are also
visible in container inspection and process arguments and may appear in logs.

## Use from the host

Run these exports on the host. A container's `127.0.0.1` points to itself.

```sh
export http_proxy=http://127.0.0.1:1080
export https_proxy="$http_proxy"
export HTTP_PROXY="$http_proxy"
export HTTPS_PROXY="$http_proxy"
export ALL_PROXY=socks5h://127.0.0.1:1080
export NO_PROXY=localhost,127.0.0.1,::1
export no_proxy="$NO_PROXY"
curl https://example.com
```

In Firefox, open **Settings → General → Network Settings → Settings** and
choose **Manual proxy configuration**:

- SOCKS Host: `127.0.0.1`; port: `1080` (or `GOST_HOST_PORT`).
- Select **SOCKS v5** and **Proxy DNS when using SOCKS v5**.
- Leave HTTP and HTTPS proxy fields empty.
- No proxy for: `localhost, 127.0.0.1, ::1`.

For a dev server listening on `0.0.0.0:8081` in the OpenCode guest, browse to
**http://opencode:8081/**. GOST resolves the Compose service name; no extra
published port is needed.

## Check the service

```sh
docker compose logs gost
docker compose stop -t 10 gost
docker compose ps -a gost
docker compose start gost
```

GOST should stop without a forced kill.
