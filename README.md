# Keetra

Talk, take screenshots, drop in files, and hand it all to your coding agent as Markdown. Keetra is a
macOS app that transcribes your voice on your Mac, in English only, and never uploads your captures.

## Install

Keetra needs an Apple Silicon Mac with macOS 15 or later.

```sh
brew install --cask marksamuelku/tap/keetra
```

### From the disk image

Download [Keetra.dmg](https://github.com/marksamuelku/keetra/releases/latest/download/Keetra.dmg), open it
and drag Keetra onto Applications. Keetra isn't notarized by Apple, so macOS refuses to open a copy
installed this way the first time:

1. Open Keetra. In the **“Keetra.app” Not Opened** dialog, choose **Done**.
2. Open System Settings, or quit it and open it again if it was already open. Go to Privacy & Security and
   scroll down to Security. Next to the line that says Keetra.app was blocked, choose **Open Anyway**, and
   confirm with Touch ID or your password.
3. In the **Open “Keetra.app”?** dialog, choose **Open Anyway**. Its default button is **Move to Trash**.

### Updates

Keetra updates itself, however you installed it. The second time you open it, it asks whether to check for
updates automatically. You can change that in Settings, and Keetra › Check for Updates… checks at once.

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
