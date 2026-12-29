# Rule - Code list

> It is very important that each rule uses a unique code. A code can only be shared by rules which give it the same meaning and the same message.

## Codes of this rule

| Contract | Constant name | Value | Shared with (CMTA/Rules) |
| --- | --- | --- | --- |
| All | TRANSFER_OK (from CMTAT) | 0 | |
| RuleConditionalTransfer | CODE_TRANSFER_REQUEST_NOT_APPROVED | 46 | RuleConditionalTransferLight, RuleConditionalTransferLightMultiToken |
| RuleConditionalTransfer | CODE_RULE_NOT_BOUND | 85 | RuleConditionalTransferLight, RuleMintAllowance, RuleIssuanceCap |

## Codes of the other rules

Codes used by [CMTA/Rules v0.7.0](https://github.com/CMTA/Rules/blob/v0.7.0/doc/README.md#rule---code-list), which is the reference for the names and the reserved codes:

| Contract | Values |
| --- | --- |
| RuleWhitelist, RuleWhitelistWrapper | 21-25 |
| RuleSanctionsList | 30-32 |
| RuleBlacklist | 36-38 |
| RuleMaxTotalSupply, RuleMaxTotalSupplyERC3643 | 50-51 |
| RuleIdentityRegistry | 55-57 |
| RuleERC2980 | 60-65 |
| RuleSpenderWhitelist | 66 |
| RuleMintAllowance | 70 |
| RuleChainlinkPoR, RuleChainlinkPoRERC3643 | 75-79 |
| RuleMaxBalance | 81-82 |
| RuleIssuanceCap | 86, and 50-51 |
| RuleReceiverWhitelist | 90 |

Warning: the CMTAT already uses the codes 0-6, and the codes 7-12 should be left free to allow further additions in the CMTAT. For your own rules, use codes above 100.
