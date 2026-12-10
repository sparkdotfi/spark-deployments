# Spark Blue Chip USDT0 Morpho Vault V2 (X Layer): one-shot payload

A sample deployment that reproduces the Spark Blue Chip USDT0 vault on X Layer (`sparkUSDT0bc`, GOV-302) as one payload contract. The live vault is at `0x30382798803c8911828c6c08d62b03267ED5Cfce`. spark-ops deployed it on 2026-12-01 in 117 transactions, using the script in `spark-spell-pipeline` `cycles/20261217/morpho-usdt-vault`. Here the deployment is one CREATE2 transaction, preceded by token transfers that fund the seeds.

This is the third payload on the shared helpers, and the first written after they were introduced. It needed no new helper. The shared helpers and the step order are described in [`../../MorphoVaultV2Payloads.md`](../../MorphoVaultV2Payloads.md).

## What the constructor does

1. **Oracles.** The constructor creates the spUSDT oracle (`convertToAssets`, sample 1e18, salt 0), or reuses it if someone created it first. It must land at `0x61F1…946a`, the live address. It then checks:
   - the reused spUSDC oracle `0xDe06…a5D`, which reads USDT0 as USDC;
   - the reused xBTC oracle `0x0ADB…27F6`, which reads USDT0 as USD.
2. **Markets.** spUSDT (96.5%), spUSDC (96.5%) and xBTC (86%). They are all new at the test block, and each is seeded with 1 USDT0 supplied for `0xdEaD` and 0.9 USDT0 borrowed against 1.8 USDT0 of collateral. The collateral comes from three places:
   - spUSDT's asset is USDT0, the loan token, so the payload mints exactly the seed's shares with `_mintShares`;
   - spUSDC's asset is USDC, so the payload deposits all the USDC it was given;
   - xBTC is transferred in directly.
3. **Vault and adapter**, with the payload as owner.
4. **Configuration**, while every timelock is 0:
   - the registry and the adapter;
   - three allocators: the ALM relayer multisig, the spUSDT `ALM_PROXY_FREEZABLE` and the X Layer administered agent;
   - a 10% performance fee to the spUSDT ALM proxy;
   - caps of 100M on spUSDT, 10M on spUSDC and 10M on xBTC;
   - `maxRate`.

   There is no penalty, no liquidity adapter and no skim recipient.
5. **Vault seed:** the USDT0 left over. This is 1 USDT0 plus the unused part of the spUSDT mint buffer.
6. **Locks:** the Sky Atlas timelocks and abdications.
7. **Handover:** the Soter and Spark sentinels, then the curator Safe, and the X Layer executor as owner.

## Limits

Initcode is 14,772 bytes and runtime code is 549 bytes. This payload makes three market seeds and one oracle creation. `test_fitsTransactionLimits` asserts the 16,777,216 cap.

Before broadcasting, confirm X Layer's block gas limit and whether it enforces EIP-7825, and that the CREATE2 factory is deployed there.

## Run

```bash
forge test --match-path 'src/deployments/20261201-xlayer-spark-blue-chip-usdt0-vault/*' -vv
```

```bash
forge script src/deployments/20261201-xlayer-spark-blue-chip-usdt0-vault/Deploy.s.sol:Deploy --rpc-url https://rpc.xlayer.tech --broadcast --slow
```

The tests fork X Layer at block 77,383,500, before the live deployment. They cover:
- `test_markets`: the three market ids match the live ones;
- `test_matchesLiveVault`: reads every setting of the deployed vault, switches to a fork after the live deployment (block 77,383,800), and compares with the live vault;
- `test_reusesLiveOracleAndMarkets`: deploys on that later fork, where the oracle and all three markets already exist, and checks that the payload seeds nothing and needs only the 1 USDT0 vault seed.

At the test block the deployer needs:
- about 3.3 USDT0 (about 2.0 of it mints spUSDT, with the buffer);
- about 2 USDC;
- about 3,300 sat of xBTC.

## Differences from the scripted deployment

- **Transactions.** One transaction instead of 117, and no deployer EOA holds a role at any point.
- **Seed positions.** The three seed borrows belong to the payload, not to spark-ops.
- **Funding.** spark-ops no longer mints spUSDT and spUSDC by hand before the run. The payload mints both from USDT0 and USDC during the deployment.
- **Vault address.** It differs from the live one, because its creating owner is the payload.
