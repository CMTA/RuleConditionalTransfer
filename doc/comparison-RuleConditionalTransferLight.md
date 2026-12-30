# RuleConditionalTransfer and RuleConditionalTransferLight

This document compares the conditional transfer rule of this repository (v0.3.0) with the light rules of [CMTA/Rules](https://github.com/CMTA/Rules/tree/v0.7.0) (v0.7.0):

- **Full**: `RuleConditionalTransfer`, this repository
- **Light**: `RuleConditionalTransferLight`
- **Light multi-token**: `RuleConditionalTransferLightMultiToken`, the light rule shared by several tokens

All three block a transfer until an operator has approved its exact sender, recipient and amount. An approval is consumed by the transfer.

<!-- toc -->

- [Which rule to choose](#which-rule-to-choose)
- [Features](#features)
  - [Request and approval](#request-and-approval)
  - [Transfers without approval](#transfers-without-approval)
  - [Transfer performed by the rule](#transfer-performed-by-the-rule)
  - [Deployment and integration](#deployment-and-integration)
- [Differences to know before choosing](#differences-to-know-before-choosing)
- [Equivalent functions](#equivalent-functions)
- [Size and gas](#size-and-gas)
- [Changing from one rule to the other](#changing-from-one-rule-to-the-other)
- [References](#references)

<!-- /toc -->

## Which rule to choose

| **Need** | **Rule** |
| :--- | :--- |
| The token holder makes the request on-chain | Full |
| A request without answer is approved after a delay (Swiss law, see [the specification](./README.md#swiss-law-requirement)) | Full |
| An approval must expire | Full |
| Mint or burn must be approved | Full |
| Free transfers between whitelisted addresses | Full |
| Gasless transactions (ERC-2771) | Full |
| Requests are handled off-chain, only the approval is on-chain | Light |
| The same transfer is approved several times in advance | Light |
| The operator approves and performs a transfer in one call, without a request from the holder | Light |
| Lowest gas cost and smallest code | Light |
| One rule for several tokens, without RuleEngine | Light multi-token |

If no line requires the full rule, prefer a light one: it has less code and no option to configure.

## Features

### Request and approval

| | **Full** | **Light** | **Light multi-token** |
| :--- | :--- | :--- | :--- |
| On-chain request by the holder | Yes | No | No |
| Cancellation by the holder | Yes, unless the operator has locked the approval | No | No |
| Approval identified by | `from`, `to`, `value` | `from`, `to`, `value` | `token`, `from`, `to`, `value` |
| Approvals of the same transfer | One at a time | Counter, no limit | Counter, no limit |
| Status | `NONE`, `WAIT`, `APPROVED`, `DENIED`, `EXECUTED`, `LOCKED` | Number of approvals left | Number of approvals left |
| Refusal recorded on-chain | Yes | No, the operator does not approve | No, the operator does not approve |
| Partial approval | Yes, refuses the request and approves a smaller amount | No, approve the other amount directly | No, approve the other amount directly |
| Time limit to approve | Yes | No | No |
| Time limit to transfer | Yes | No, an approval never expires | No, an approval never expires |
| Automatic approval after a delay | Option | No | No |
| Removal of an approval by the operator | `resetRequestStatus` | One, or all of the same transfer | One, or all of the same transfer |
| Batch functions | Yes | No | No |
| List of the requests on-chain | Yes, by id and by status | No, use the events | No, use the events |

### Transfers without approval

| | **Full** | **Light** | **Light multi-token** |
| :--- | :--- | :--- | :--- |
| Mint and burn | Need an approval, unless the options authorize them | Always authorized | Always authorized |
| Between whitelisted addresses | Option, with a whitelist from CMTA/Rules | No | No |
| Amount of zero | Always authorized, changes nothing | Needs an approval | Needs an approval |
| `forcedTransfer` of the CMTAT | Rule not called | Rule not called | Rule not called |
| `forcedTransfer` of an ERC-3643 token (T-REX v4) | Needs an approval, which the holder can cancel unless it is locked | Needs an approval, which only the operator can cancel | Not supported with ERC-3643 |

### Transfer performed by the rule

The holder must first give an ERC-20 allowance to the rule, in all cases.

| | **Full** | **Light and Light multi-token** |
| :--- | :--- | :--- |
| How | Option `AUTOMATIC_TRANSFER`, when a request is approved | Function `approveAndTransferIfAllowed` |
| Request of the holder | Required | Not required |
| Allowance too low | The request is approved, without the transfer | Reverts, no approval is left |
| Balance too low | The request is approved, without the transfer | Reverts, no approval is left |
| The token does not call the rule back | Reverts | Reverts |

### Deployment and integration

| | **Full** | **Light** | **Light multi-token** |
| :--- | :--- | :--- | :--- |
| Set directly on a CMTAT | Yes | Yes | Yes |
| Behind a RuleEngine | Yes | Yes | No, see [below](#differences-to-know-before-choosing) |
| Number of tokens | One | One | Several |
| Constructor | Admin or owner, forwarder, RuleEngine, options | Admin or owner | Admin or owner |
| Access control | Roles, or `Ownable2Step` | Roles, or `Ownable2Step` | Roles, or `Ownable2Step` |
| Operator role | `RULE_CONDITIONAL_TRANSFER_OPERATOR_ROLE` | `OPERATOR_ROLE` | `OPERATOR_ROLE` |
| Binding role | `COMPLIANCE_MANAGER_ROLE` | `COMPLIANCE_MANAGER_ROLE` | `COMPLIANCE_MANAGER_ROLE` |
| Gasless (ERC-2771) | Yes | No | No |
| Code if the transfer is not approved | 46 | 46 | 46 |
| Code if the rule is not bound | 85 | 85 | 46 for a transfer, 0 for a mint or a burn |
| Tested with | CMTAT v3.3.0 and v3.0.0 | CMTAT v3.3.0 and v3.0.0 | CMTAT v3.3.0 and v3.0.0 |
| External audit | No | No | No |

## Differences to know before choosing

- **Power of the operator.** With a light rule, the operator can send the tokens of any holder who gave an allowance to the rule, to any address, within this allowance. With the full rule, the automatic transfer only applies to a request made by the holder.
- **Mint and burn.** With the default options (`false`), the full rule blocks a mint or a burn without approval. The light rules never do.
- **Approvals without end.** With a light rule, an approval stays valid until it is used or removed. If the situation of a holder changes, the operator must remove the approvals.
- **Actions of the holder.** With the full rule, a new request for a transfer already approved puts it back in `WAIT`, and the approval is lost. After a refusal, the holder can not make the same request again until the operator resets it. With a light rule, the holder has no effect on the approvals. The full rule gives the same result with a locked approval, until its deadline.
- **Growing storage.** Anyone can create requests in the full rule, so `getRequestByStatus` can become too expensive. Use `getRequestByStatusInRange` or the events. In the light rules, only the operator adds data.
- **Amount of zero.** A light rule refuses a transfer of zero token without approval. This differs from what CMTAT v3.3.0 asks of a rule. The documentation of CMTA/Rules lists it as a known gap.
- **Several tokens.** The full rule and the light rule do not store the token in the approval. Use one rule for each token, and a RuleEngine which serves only this token. The light multi-token rule separates the tokens, but only if each token calls it directly: behind a RuleEngine, it sees the engine instead of the token.

## Equivalent functions

The light multi-token rule has the same functions as the light rule, with `token` as first parameter.

| **Action** | **Full** | **Light** |
| :--- | :--- | :--- |
| Request a transfer | `createTransferRequest` | - |
| Cancel a request | `cancelTransferRequest` | - |
| Approve a request | `approveTransferRequest`, `approveTransferRequestWithId` | - |
| Approve without a request | `createTransferRequestWithApproval`, `createTransferRequestWithLockedApproval` | `approveTransfer` |
| Approve and transfer | `approveTransferRequest` with the option `AUTOMATIC_TRANSFER` | `approveAndTransferIfAllowed` |
| Refuse | `approveTransferRequest` with `isApproved` set to `false` | - |
| Remove an approval | `resetRequestStatus` | `cancelTransferApproval` (one), `resetApproval` (all) |
| Read an approval | `getRequestTrade` | `approvedCount` |
| Check a transfer | `detectTransferRestriction`, `canTransfer` | Same. Light multi-token: `detectTransferRestrictionForToken`, `canTransferForToken` |
| Bind | `bindToken`, `bindRuleEngine` | Same. Light multi-token: `bindToken` only |

Behind a RuleEngine, the light rule also needs `bindToken` to use `approveAndTransferIfAllowed`. The full rule does not: the token of the automatic transfer is set in the option.

## Size and gas

Measured with the settings of this repository: solc 0.8.39, optimizer with 200 runs, EVM version *osaka*. The maximum size of a contract is 24,576 bytes.

| **Runtime size (bytes)** | **Roles** | **`Ownable2Step`** |
| :--- | ---: | ---: |
| Full | 14,981 | 14,063 |
| Light | 6,731 | 5,780 |
| Light multi-token | 6,153 | 5,240 |

Gas, measured with v0.2.0, of each call sent as a separate transaction, including the base cost of 21,000, with the role version bound directly to a token:

| **Call** | **Full** | **Light** |
| :--- | ---: | ---: |
| Request by the holder, first time | 183,103 | - |
| Approval of this request | 53,592 | - |
| Approval without a request, first time | 190,999 | 49,407 |
| Approval without a request, same transfer after its execution | 48,668 | not measured |
| Consumption of the approval (`transferred`) | 46,128 | 27,732 |

`transferred` is normally called by the token during a transfer, so its base cost is not paid again. What matters is the difference: about 18,000 gas more for each transfer with the full rule. These figures are orders of magnitude, not a benchmark: they change with the options, the RuleEngine and the values already stored.

## Changing from one rule to the other

The requests and approvals are not migrated.

1. Deploy the new rule and bind it.
2. From light to full, choose the options. To keep free mint and burn, set `authorizedMintWithoutApproval` and `authorizedBurnWithoutApproval` to `true`.
3. Create again on the new rule the approvals which must be kept.
4. Replace the old rule in the RuleEngine, or on the token.
5. If an allowance was given to the old rule, the holders must revoke it and, if needed, give one to the new rule.
6. Update the applications: the functions, the events and the operator role are different.

## References

- CMTA, *Rules*, v0.7.0, 2026-10-28: [RuleConditionalTransferLight](https://github.com/CMTA/Rules/blob/v0.7.0/doc/technical/contracts/RuleConditionalTransferLight.md), [RuleConditionalTransferLightMultiToken](https://github.com/CMTA/Rules/blob/v0.7.0/doc/technical/contracts/RuleConditionalTransferLightMultiToken.md) and [source code](https://github.com/CMTA/Rules/tree/v0.7.0/src/rules/operation), accessed 2026-12-29
- [Specification of RuleConditionalTransfer](./README.md)
