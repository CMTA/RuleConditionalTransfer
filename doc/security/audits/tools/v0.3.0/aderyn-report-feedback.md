# Aderyn v0.3.0 - Assessment

```bash
aderyn . --src src
```

Aderyn 0.6.5: 9 findings. Report: [aderyn-report.md](./aderyn-report.md).

**No finding requires a change.** Each one was checked against the code.

| ID | Finding | Instances | Assessment | Reason |
|---|---|---|---|---|
| H-1 | Storage Array Edited with Memory | 1 | False positive | `changeLockDeadline` copies the addresses and the value of a request in memory, only to emit the event. The copy is never changed: `_setLocked` writes the deadline and the status directly in the storage. |
| H-2 | Reentrancy: State change after external call | 1 | False positive | `setConditionalWhitelist` checks the new whitelist before it saves the address. The external calls are view functions, executed with `STATICCALL`, which can not change a state. Only the operator can call it. |
| L-1 | Centralization Risk | 5 | By design | The rule needs an operator. The [trust model](../../../../README.md#trust-model) describes what each role can do. |
| L-2 | Unspecific Solidity Pragma | 6 | By design | `^0.8.27` allows an integrator to compile with another version. The project itself is compiled with 0.8.39, fixed in `foundry.toml` and `hardhat.config.js`. |
| L-3 | Address State Variable Set Without Checks | 1 | By design | The zero address removes the conditional whitelist. |
| L-4 | PUSH0 Opcode | 6 | By design | The EVM version is *osaka*. The [compatibility section](../../../../README.md#versions) asks to check that the target chain supports it. |
| L-5 | Empty Block | 4 | False positive | The access control functions have an empty body: the check is in their modifier. |
| L-6 | Loop Contains `require`/`revert` | 7 | By design | A batch reverts entirely if one request can not be processed. This is documented in the [batch section](../../../../README.md#batch). |
| L-7 | Costly operations inside loop | 7 | By design | Each request of a batch has its own storage. |

## Difference with v0.2.0

H-1 is new and comes from `changeLockDeadline`. The other findings are the same as in the [previous report](../v0.2.0/aderyn-report.md), where H-2 is H-1. L-6 and L-7 have one more instance each, the new batch function.
