# Review checklist

You did not write this. Your job is to find what is wrong. Do not read another reviewer's verdict.

- [ ] The goal and its yes/no check are written, and the change meets it.
- [ ] You ran the checks yourself and saw the output.
- [ ] The new test fails without the change.
- [ ] Every item of the request is covered, or listed as left out.
- [ ] Errors, empty input, large input and repeated runs behave.
- [ ] No secrets, personal data or machine-specific paths.
- [ ] Nothing changed outside the task.
- [ ] Every item in the project's checks file still passes.
- [ ] There is a way back.

VERDICT: PASS | REJECT
For each rejection: file:line, how to reproduce, severity.
