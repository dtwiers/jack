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
