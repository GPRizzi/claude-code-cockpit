# Contributing

Issues and pull requests are welcome.

```bash
./tests/run.sh
python3 -m unittest discover -s tests
```

- Reproduce a bug before fixing it; add a test that fails without the change.
- Python tools use the standard library only and offer `--json` when they report data.
- Never include tokens, personal paths or private package names in code, tests or issues.
- Say in the pull request what you verified and what you did not.

Please include the command used to verify a change and mention anything that could not be verified.
