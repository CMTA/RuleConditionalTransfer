# Slither v0.2.0 - Assessment

```bash
slither . --checklist --filter-paths "node_modules,lib,test,forge-std,mocks"
```

Slither 0.11.6: 87 contracts analyzed with the dependencies, 102 detectors, 28 results. Report: [slither-report.md](./slither-report.md).

**No finding requires a change.** Each one was checked against the code.

| Detector | Impact | Results | Assessment | Reason |
|---|---|---|---|---|
| `arbitrary-send-erc20` | High | 1 | False positive | `_automaticTransfer` only handles a request with the status `WAIT`, which only the token holder can create (`createTransferRequest` uses the caller as `from`). It also needs the approval of the operator and an ERC-20 allowance given to the rule by the holder. An operator can not trigger it with `createTransferRequestWithApproval`. |
| `incorrect-equality` | Medium | 1 | False positive | `getRequestByStatusInRange` compares two values of an enum, in a view function. There is no balance or amount. |
| `calls-loop` | Low | 2 | By design | A batch of approvals with the automatic transfer calls the token for each request. The token is chosen by the operator, who also chooses the size of the batch. |
| `timestamp` | Low | 8 | By design | The time limits and the automatic approval are functions of the rule, with delays in days. Three of the eight results only compare a status or an address: the tool follows the storage of the request, which contains dates. |
| `costly-loop` | Informational | 3 | By design | `++requestId` in the three batch functions: each new request needs its own id. The caller chooses the size of the batch. |
| `dead-code` | Informational | 2 | False positive | `_msgData` in the two deployable contracts. The compiler requires this override, because two parent contracts define it. |
| `naming-convention` | Informational | 11 | Cosmetic | Names of five events, three structures, a mapping and a parameter. They are kept from v0.1.0 to limit the changes for the integrators. |

## Difference with v0.1.0

The [previous report](../v0.1.0/slither-report.md) concerns the code when it was in the RuleEngine repository, with other rules and another version of the tool. The numbers can not be compared.
