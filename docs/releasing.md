# Releasing

A pushed tag `v<version>` runs `.github/workflows/release.yml`. It builds the app, signs it with the
release certificate, checks it against `.github/release-requirement.txt`, and publishes a GitHub release
with three files:

| File | For |
|---|---|
| `Keetra-<version>.zip` | the cask and Sparkle |
| `Keetra.dmg` | a manual install. The name never changes, so `https://github.com/marksamuelku/keetra/releases/latest/download/Keetra.dmg` always gives the newest one. It is unsigned on purpose: `docs/decisions/0017-unsigned-disk-image.md` |
| `appcast.xml` | Sparkle: every copy of the app reads the latest release's |

Then it writes `Casks/keetra.rb` in `marksamuelku/homebrew-tap` from `.github/keetra.rb`. Change the cask
here, never in the tap, where the next release overwrites it.

`docs/decisions/0016-releases-follow-slashie.md` says why it works this way.

## Cut a release

1. Write the notes in `docs/releases/v<version>.md`, in the format below, and merge them to `main`.
2. Tag a commit on an up-to-date `main` that holds the notes, and push the tag:

   ```sh
   git switch main && git pull
   git tag v0.2.0
   git push origin v0.2.0
   gh run watch
   ```

- Only a plain `vMAJOR.MINOR.PATCH` tag releases. The tag without its `v` is both the version and the
  build number. Any other `v*` tag fails the run before it builds anything.
- Each release needs a higher version than the last, or Sparkle never offers it.
- The website has no part in this: a release neither needs it nor starts it.

### Release notes

People read them in Sparkle's update window and on the GitHub release page. Write for someone who uses
Keetra, not for the code:

```md
### Search
- **Names:** search finds a capture by its name.
```

- `###` groups, each with `- ` bullets. Only bold, code and `https` links inside a bullet.
- No `#` title: GitHub and Sparkle each show their own.
- No images: Sparkle doesn't draw them.
- No PR or issue numbers, code symbols or file paths.

## When a run fails

- **Before "Publish":** nothing was published. For a missing secret, set it and rerun. When signing says
  "The timestamp service is not available", Apple's server didn't answer: rerun. For anything
  that needs a commit, fix it on `main`, then move the tag:
  `git push --delete origin v0.2.0 && git tag -d v0.2.0`, and tag again.
- **At "Update the Homebrew cask":** the release is out, but the tap still names the previous one, and a
  rerun of the whole run stops at "Publish". Most likely `HOMEBREW_TAP_TOKEN` has expired. Set a new one,
  then take the release back and tag the same commit again. The delete also removes the local tag, so save
  its commit first:

  ```sh
  sha=$(git rev-list -n 1 v0.2.0)
  gh release delete v0.2.0 --cleanup-tag --yes
  git tag -f v0.2.0 "$sha" && git push origin v0.2.0
  ```

## Take a release back

```sh
gh release delete v0.2.0 --cleanup-tag
```

- The release before it becomes the latest again, for the feed and the `Keetra.dmg` link. Copies that
  already updated stay on the version you took back, so ship a fix with a higher version.
- The tap still names the deleted zip, so `brew install` fails until its last commit is reverted: in a
  clone of `marksamuelku/homebrew-tap`, `git revert --no-edit HEAD && git push`. Check with `git show`
  first that the last commit is this release's: the tap holds other apps' casks too.
- To take back a release that isn't the newest, delete it and leave the tap alone.

## Secrets

The workflow reads four repository secrets, and stops before the build when one is missing. GitHub can't
show them again once they are set.

| Secret | What |
|---|---|
| `RELEASE_CERTIFICATE_P12` | the signing certificate and its private key, as a password-protected `.p12`, in base64 |
| `RELEASE_CERTIFICATE_PASSWORD` | that `.p12`'s password |
| `SPARKLE_PRIVATE_KEY` | Sparkle's private EdDSA key |
| `HOMEBREW_TAP_TOKEN` | a fine-grained token that can write to `marksamuelku/homebrew-tap` |

Two public values are committed, and must match the secrets: `SUPublicEDKey` in `project.yml`, and the
certificate's SHA-1 in `.github/release-requirement.txt`.

**Back up the `.p12`, its password and the Sparkle key in the password manager.** With a new certificate,
every person loses Keetra's Microphone and Screen Recording permission on the next update. The pinned
requirement makes such a release fail instead of shipping. Without the Sparkle key, no update can reach the
copies already installed.

### Make the certificate

Only once, or to replace a lost one. Use `/usr/bin/openssl`: `security import` can read its `.p12`.

```sh
cd "$(mktemp -d)"
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=Keetra Release" \
  -addext "basicConstraints=critical,CA:false" -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=critical,codeSigning" -keyout key.pem -out cert.pem
/usr/bin/openssl pkcs12 -export -inkey key.pem -in cert.pem -name "Keetra Release" \
  -out keetra-release.p12
base64 -i keetra-release.p12 | gh secret set RELEASE_CERTIFICATE_P12 --repo marksamuelku/keetra
gh secret set RELEASE_CERTIFICATE_PASSWORD --repo marksamuelku/keetra
/usr/bin/openssl x509 -in cert.pem -noout -fingerprint -sha1 | cut -d= -f2 | tr -d ':' | tr 'A-F' 'a-f'
```

The export and `gh secret set` ask for the password. The last line prints the SHA-1. Commit it as the only
line of `.github/release-requirement.txt`:

```
identifier "dev.marksamuelku.Keetra" and certificate leaf = H"<SHA-1>"
```

Save the `.p12` and its password in the password manager, then
`rm -P key.pem cert.pem keetra-release.p12`.

### Make the Sparkle key

Only once. From the repository, after `make build` has fetched Sparkle's tools. The key stays in the login
keychain, under the account `keetra`, and macOS asks to let `generate_keys` use it.

```sh
bin=.build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin
dir=$(mktemp -d)
$bin/generate_keys --account keetra
$bin/generate_keys --account keetra -x "$dir/sparkle-key"
gh secret set SPARKLE_PRIVATE_KEY --repo marksamuelku/keetra < "$dir/sparkle-key"
$bin/generate_keys --account keetra -p
```

The last line prints the public key: commit it as `SUPublicEDKey` in `project.yml`, and run `make install`.
Save `$dir/sparkle-key` in the password manager, then `rm -P "$dir/sparkle-key"`.

### Make the tap token

1. Open <https://github.com/settings/personal-access-tokens/new>.
2. Resource owner `marksamuelku`. Pick an expiration and note the date: after it, a release fails at
   "Update the Homebrew cask".
3. Repository access: **Only select repositories**, `marksamuelku/homebrew-tap`.
4. Permissions: Repository permissions, **Contents: Read and write**.
5. Generate it, copy it, and set it from the clipboard. This strips a stray space, which would make the
   clone fail:

   ```sh
   pbpaste | tr -d '[:space:]' | gh secret set HOMEBREW_TAP_TOKEN --repo marksamuelku/keetra
   ```
