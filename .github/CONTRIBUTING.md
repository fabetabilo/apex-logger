# Contributing

Please feel free to contribute by reporting bugs and suggesting features :)

## Reporting a bug

1. Go to [Issues → New issue](https://github.com/fabetabilo/apex-logger/issues/new/choose) and pick **Bug report**.
2. Search [existing issues](https://github.com/fabetabilo/apex-logger/issues?q=is%3Aissue) first, please avoid opening a duplicate.
3. Fill in every field as detailed as you can.

### How to write a good report

- **Title** — one line, what breaks. E.g. `LOG enabled mid-race gets stuck on "Waiting for stint"`.
- **Apex version** — the version you were running when it happened, not necessarily the latest.
- **CSP version** — the Custom Shaders Patch version in use.
- **Active mode** — LOG, TX, both, none, or Tools, as it was when the bug hit.
- **What happened** — describe the result, including the exact state you ended up in (e.g. `Waiting for stint`).
- **Steps to reproduce** — number them. Be exact about track position, lap number, pit vs. track, and the precise moment any mode was toggled. "Enabled LOG before starting lap 2" is useful; "enabled LOG at some point" is not.
- **Expected behavior** — what should have happened instead.
- **Logs / screenshots** — paste the log output or drag in a screenshot of the state.

### Narrow it down (optional but helpful)

If you can, note what changes the result:

- Does it happen on every lap, or only the first?
- Does it happen with TX too, or only LOG?
- Is it track- or car-specific?

One line like this often points straight at the cause.

## Suggesting a feature

Open a **Feature request** issue. Describe the problem you're trying to solve first, then the solution you have in mind.
