# Held-Out Blood Evaluation Suite

This directory holds a self-contained, compiler-verified Blood `0.0.30` workspace
(`evals/corpus/`) and a declarative evaluation specification (`evals/cases.json`)
used to measure `bleedwire` accuracy without overfitting to `bleedwire`'s own `src/`.

## Corpus Layout (`evals/corpus/`)

A three-package financial ledger workspace:

- `packages/money` (`money`): `Currency` & `MoneyError` enums, `Auditable` trait +
  `impl`, `Money` struct with methods (`new`, `add`, `scale_bps`, `is_zero`),
  `format_cents`, an intentional dead private helper (`legacy_round_half_up`), and
  unit tests (`currency_tests.blood`).
- `packages/ledger` (`ledger`, depends on `money`): `EntryKind` & `LedgerError`
  enums, `Entry` struct, `validate_entry`, `compute_fee`, a deliberate
  local-shadowing trap (`shadowed_demo` with a parameter named `validate_entry` and
  a local named `compute_fee`), a multi-hop posting/reconciliation call chain
  (`post_batch -> post_entry -> apply_fee_and_validate -> validate_entry/compute_fee`,
  `reconcile_balances -> summarize_entries -> format_cents`), an intentional Type-2
  structural clone pair (`normalize_debit_window` / `normalize_credit_window`), an
  intentional dead private helper (`unused_checksum`), and unit tests
  (`posting_tests.blood`).
- `packages/cli` (`ledger.cli`, depends on `money` and `ledger`): entry point
  `main` calling `run_settlement`.

The corpus itself passes `blood check .` and `blood test .` under Blood `0.0.30`.

## Running

```bash
bash scripts/eval.sh
# Override binary path or write machine-readable metrics:
BIN=./target/bleedwire EVAL_JSON_OUT=/tmp/eval.json bash scripts/eval.sh
```

`scripts/eval.sh` exits non-zero if any precision, recall, retrieval hit-rate, or
XML/JSON determinism metric falls below the thresholds in `evals/cases.json`, or if
any explicitly forbidden symbol (such as a shadowed local binding) appears in results.
