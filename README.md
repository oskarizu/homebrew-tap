# homebrew-tap

Homebrew tap for [git-nav](https://github.com/oskarizu/git-nav-rs), a fast,
keyboard-driven navigator for your local git repositories.

## Install

```sh
brew install oskarizu/tap/git-nav
```

This installs the prebuilt `git-nav` binary from the GitHub release (macOS
arm64 and Intel, Linux arm64 and x86_64). To get the `gnav` shell function,
follow the notes `brew` prints after the install, or see the
[git-nav README](https://github.com/oskarizu/git-nav-rs#readme).

## Linux requirements

The Linux binaries are built on Ubuntu 22.04, so they need glibc 2.35 or
newer (Ubuntu 22.04+, Debian 12+, Fedora 36+). On older systems such as
RHEL 9 or Debian 11 the binary will not run. Use `cargo install --locked
git-nav` there instead.

## How the formula is updated

Every `git-nav` release gets a formula bump pull request in this repo. A
script downloads the four release tarballs, checks each sha256, and verifies
the GitHub build attestation before rendering the formula. CI re-checks the
same things and runs `brew install` and `brew test` on each platform. A
daily check fails if the formula falls behind the latest release.

The design is recorded in
[ADR 0003](https://github.com/oskarizu/git-nav-rs/blob/main/docs/decisions/0003-homebrew-tap.md).

## License

[MIT](LICENSE). `git-nav` itself is dual-licensed under MIT or Apache-2.0.
