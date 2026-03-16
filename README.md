# Jack

To start your Phoenix server:

* Run `mix setup` to install and setup dependencies
* Start Phoenix endpoint with `mix phx.server` or inside IEx with `iex -S mix phx.server`

Now you can visit [`localhost:4000`](http://localhost:4000) from your browser.

Ready to run in production? Please [check our deployment guides](https://hexdocs.pm/phoenix/deployment.html).

## Learn more

* Official website: https://www.phoenixframework.org/
* Guides: https://hexdocs.pm/phoenix/overview.html
* Docs: https://hexdocs.pm/phoenix
* Forum: https://elixirforum.com/c/phoenix-forum
* Source: https://github.com/phoenixframework/phoenix

## OpenID Connect (OIDC) Authentication

This application supports OpenID Connect authentication. When configured, users can log in via an OIDC provider (e.g., Keycloak).

### Environment Variables

Set the following environment variables to enable OIDC:

| Variable | Required | Description |
|----------|----------|-------------|
| `JACK_OPEN_ID_PROVIDER_CLIENT_ID` | Yes | OAuth2 client ID from your OIDC provider |
| `JACK_OPEN_ID_PROVIDER_CLIENT_SECRET` | Yes | OAuth2 client secret from your OIDC provider |
| `JACK_OPEN_ID_PROVIDER_ISSUER` | Yes | OIDC issuer URL (e.g., `https://keycloak.example.com/realms/myrealm`) |

### Keycloak Configuration

For Keycloak, configure:

1. Create a new client in your realm with:
   - Client ID: Your chosen `JACK_OPEN_ID_PROVIDER_CLIENT_ID`
   - Client Protocol: `openid-connect`
   - Access Type: `confidential`
   - Valid Redirect URIs: `https://your-app-domain/auth/callback`

2. Get the client secret from the Credentials tab

3. Set the issuer URL to: `https://keycloak-domain/realms/your-realm-name`

### Example

```bash
export JACK_OPEN_ID_PROVIDER_CLIENT_ID="my-phoenix-app"
export JACK_OPEN_ID_PROVIDER_CLIENT_SECRET="your-client-secret"
export JACK_OPEN_ID_PROVIDER_ISSUER="https://auth.example.com/realms/myrealm"
```

### Development

OIDC is optional in development. The application will start without OIDC configured, but the `/auth/authorize` endpoint will return an error if accessed.

# Dev Notes

While I'm developing this, I need to make notes of the ridiculously long FFmpeg command switches that work well for my setup. Here goes:

```sh
ffmpeg -i "INPUT_FILE" \
    -c:v libx265 -preset slow -crf 22 \
    -x265-params "hdr-opt=1:colorprim=bt2020:transfer=smpte2084:colormatrix=bt2020nc:master-display=G(13250,34500)B(7500,3000)R(34000,16000)WP(15635,16450)L(10000000,1):max-cll=1000,400:aq-mode=3:aq-strength=1.0:deblock=-1,-1:psy-rd=2.0:psy-rdoq=1.0:rd=4:me=3:subme=3:bframes=8:ref=4:keyint=240:min-keyint=23:scenecut=40:no-sao=1:high-tier=1:rc-lookahead=40" \
    -color_primaries bt2020 -color_trc smpte2084 -colorspace bt2020nc \
    -c:a copy \
    -movflags +faststart \
    -c:s copy -metadataa:s:s:0 language=eng \
    "OUTPUT_FILE"
```

Notes:
https://github.com/automatic-ripping-machine/automatic-ripping-machine/wiki/MakeMKV-Codes
