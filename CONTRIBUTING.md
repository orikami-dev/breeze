# Contributing to Breeze

Thank you for your interest in Breeze! Bug reports, ideas and pull requests are welcome.

## Reporting a bug or an idea

Open an [issue](https://github.com/orikami-dev/breeze/issues) with the template. For a bug, give your Breeze version (Settings > About and help), your device and Android version, and the steps to reproduce it.

## Pull requests

1. Fork the repository and create a branch for your change.
2. Keep Breeze's code in `lib/ongaku/`. Musify's own files (the rest of `lib/`) only get small hooks, each listed in [ONGAKU.md](ONGAKU.md), so upstream Musify updates keep merging.
3. Add tests for your logic, then run `dart format lib test`, `flutter analyze` and the tests you touched.
4. Open a pull request and describe your change.

Texts are short and simple; French uses « vous ».

Bugs that also exist in Musify are best reported to [Musify](https://github.com/gokadzev/Musify) too.

## Code of Conduct

All contributors are expected to follow the [code of conduct](CODE_OF_CONDUCT.md).

## License

By contributing, you agree that your contributions are distributed under the project's license, the GNU GPL v3.0.
