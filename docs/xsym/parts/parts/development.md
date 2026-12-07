Clone the repository alongside the local pfig and xsym checkouts. Activate
a project virtual environment named `npkglib`, then install the development
dependencies using the local copies of pfig and xsym:

```bash
git clone https://github.com/tracecutter/npkglib.git
cd npkglib
python -m pip install -e '../pfig' -e '../xsym' -e '.[dev]'
```

To build docs locally:

```bash
make docs
```

Run checks:

```bash
make check
```

Run tests, including the self-documentation comparison:

```bash
make test
```

If the self-documentation test reports drift, review the side-by-side diff.
Approve intentional changes and rerun the strict check:

```bash
make test-docs-ok
make test-docs-strict
```

Release preflight requires the generated README and Sphinx sources to match
their approved versions.
