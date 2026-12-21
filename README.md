# Keetra

Talk, take screenshots, drop in files, and hand it all to your coding agent as Markdown. Keetra is a
macOS app that transcribes your voice on your Mac and never uploads your captures.

**Status:** early development. There is no release yet.

It will need an Apple Silicon Mac with macOS 15 or later.

## Build from source

You need Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
make run
```

`make test` runs the tests. [PRODUCT.md](PRODUCT.md) says what Keetra will and won't do.

## Website

`site/` is the website. Open `site/index.html` to see it. To publish it, run the Pages workflow by hand.

## License

[MIT](LICENSE)
