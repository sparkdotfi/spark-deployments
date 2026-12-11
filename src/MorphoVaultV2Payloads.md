# One-shot Morpho Vault V2 payloads

A payload contract that creates a Morpho Vault V2, its Morpho Market V1 adapter V2, and the Morpho Blue markets it lends to, all in its constructor. The deployment is one CREATE2 transaction, preceded by token transfers that fund the seeds. No EOA ever holds a role on the vault: the payload is owner and curator while it configures, then hands both roles over and keeps none. If any step fails, the whole deployment reverts.

Deployments built this way:

| Folder | Vault | What it shows |
|---|---|---|
| `deployments/20261201-mainnet-sentora-spark-pyusd-vault` | Sentora x Spark PYUSD, Ethereum | Four token-collateral markets seeded in a loop, one of them already live; a force-deallocate penalty; four sentinels |
| `deployments/20261111-xlayer-spark-blue-chip-usdc-vault` | Spark Blue Chip USDC, X Layer | A vault oracle created by the payload; two of the three markets already live; vault-token collateral |
| `deployments/20261201-xlayer-spark-blue-chip-usdt0-vault` | Spark Blue Chip USDT0, X Layer | Three new markets; spUSDT collateral minted from USDT0, the loan token itself; three allocators |
| `deployments/20261205-xlayer-spark-spusdg-market` | No vault: the spUSDG/USDC market only | Step 1 alone, with no vault role: adding a market to an existing vault, or splitting a large vault deployment |

## Files

| File | What it holds |
|---|---|
| `MorphoVaultV2PayloadBase.sol` | Step-level helpers with primitive arguments, which the payloads call in order |
| `MorphoVaultV2DeployBase.sol` | `_fundAndDeploy`: funds the payload's CREATE2 address, then deploys it |
| `MorphoVaultV2TestBase.t.sol` | Assertions the deployment tests call with literal values |
| `interfaces/IMorphoLike.sol`, `interfaces/IMorphoVaultV2Like.sol` | Minimal Morpho Blue, oracle and Vault V2 interfaces |

There is no shared configuration struct. Each deployment folder has:
- a `...Config` contract of constants, plus its own `_marketParams()` and `_seedFunding()`;
- a `...Payload` contract whose constructor calls the helpers explicitly, so it reads as the deployment;
- a `Deploy.s.sol` that calls `_fundAndDeploy`;
- tests that call the shared assertions with the deployment's values.

## The constructor's steps

| Step | Helpers | Rule the helper keeps |
|---|---|---|
| 1. Oracles | `_getOrCreateVaultOracle`, `_checkFactoryOracle`, `_checkVaultOracle`, `_checkFeedOracle` | A created oracle must land at its predicted address. One created earlier by anyone is reused |
| 1. Markets | `_needsSeed`, `_mintShares` or `_depositAllInto`, `_createAndSeedMarket` | A market that already has supply is used as it is. A seeded market is at 90% utilization, and the seed borrow stays with the payload. A payload with no vault seed sends the borrowed loan token on with `_transferAll` |
| 2. Vault and adapter | `_createVault`, `_createAdapter` | The adapter's IRM is checked |
| 3. Owner settings | direct calls: `setCurator(address(this))`, `setName`, `setSymbol` | |
| 4. Curator settings | `_setAdapterRegistry`, `_addAdapter`, `_addAllocator`, `_setPerformanceFee`, `_setManagementFee`, `_setForceDeallocatePenalty`, `_setAdapterCaps`, `_setMarketCaps` | The fee recipient is set before its fee. Every absolute cap gets a 100% relative cap |
| 5. Allocator settings | direct call: `setMaxRate`, with the payload added as a temporary allocator | |
| 6. Vault seed | `_seedVault` | All of the loan token left in the payload goes to `0xdEaD`, and at least a minimum |
| 7. Locks | `_lockAdapter`, `_lockVault` | The Sky Atlas timelocks and abdications. Abdications come before `abdicate`'s timelock is raised, and `increaseTimelock` is raised last |
| 8. Handover | direct calls: `setIsSentinel`; then `_handOver` | Refuses an unlocked vault or adapter. Removes the payload as allocator, hands over the owner role last, and checks that the payload keeps no role |

Calling steps out of order mostly reverts by itself:
- a curator call after step 7 fails its timelock;
- a curator call before `setCurator(address(this))`, or after the handover, fails its role check.

For a setting no helper covers, the payload calls `_submitAndExecute` directly. A setting the payload doesn't need is simply not called; for example, the X Layer payloads set no force-deallocate penalty.

### Vault-token collateral

When a market's collateral is an ERC4626 vault, the payload is funded with that vault's asset and mints the collateral during the deployment. It uses one of two helpers:
- `_mintShares(vault, shares)`, when the vault's asset is also the loan token (spUSDC in a USDC vault, spUSDT in a USDT0 vault). It takes exactly what the seed needs, and the rest of the loan token is left for the market supplies and the vault seed. Any funding buffer ends up in the vault seed.
- `_depositAllInto(vault)`, when the vault's asset is used for nothing else (spUSDG, or spUSDC in a USDT0 vault). Any funding buffer becomes extra seed collateral.

### Seed funding

`_seedFunding(bufferBps)` lives in each deployment's `...Config` contract. It is a view that returns the tokens and amounts the payload needs before deployment, counting only the markets that still need seeding. Two helpers support it:
- `_vaultCollateralAssets` prices vault shares the way the vault's oracle will, even before that oracle exists;
- `_withBuffer` adds the price buffer.

`Deploy.s.sol` and the tests both call `_seedFunding`, so the funding, the deployment and the tests cannot drift apart.

## Limits

| Limit | Value | Payloads |
|---|---|---|
| Initcode, EIP-3860 | 49,152 bytes | 10.9–14.8 KB (solc 0.8.34, optimizer 200 runs) |
| Runtime code, EIP-170 | 24,576 bytes | 549 bytes: only `report()` |
| Gas per transaction, EIP-7825 | 16,777,216 | Estimated at 11–12M for PYUSD. `test_fitsTransactionLimits` asserts the limit for each deployment |

Gas is the binding limit: `createVaultV2` alone costs about 4.5M, and each market, seed and cap adds to that. If a larger vault goes over the cap, split the oracle and market steps into an earlier payload shaped like `20261205-xlayer-spark-spusdg-market`. Those steps need no role on the vault, and the vault payload then finds its markets seeded and leaves them as they are.

## Adding a deployment

1. Copy the folder closest to the new vault.
2. Rewrite its `...Config` constants, `_marketParams()` and `_seedFunding()`.
3. Edit the constructor: add or remove helper calls and markets, and choose `_mintShares` or `_depositAllInto` for each vault-token collateral.
4. Point the tests at the new values. If a live or reference vault exists, compare against it with `_vaultSettings` and `_assertSameSettings`.
5. Keep the checks every vault test has:
   - `_assertNotAllocatorOrSentinel` for the owner, the curator and any Liquidity Layer proxy that receives fees but must not allocate;
   - a `test_deploymentEvents` that records the logs around the deployment, then checks with `_assertRoleEvents` that the allocator and sentinel events come in order (the payload is added as allocator, then removed), and with `_assertOnlySeedMint` that the seed to DEAD is the only share mint.
6. If a spell will onboard the vault to the Spark Liquidity Layer, add a `test_liquidityLayerOnboarding` with `_assertLiquidityLayerOnboarding` and the spell's values. It acts as the Spark Proxy or the chain's Spark Executor to set the rate limits and the maximum exchange rate, then deposits up to the limit through the controller and withdraws it all. The spell itself stays in spark-spells: those settings need governance's role.

Only add a helper to the base when a deployment needs it, so the base carries no untested paths. Examples are a liquidity adapter, a skim recipient, a second adapter, or gates.
