# spUSDG / USDC Morpho Blue market (X Layer): one-shot payload

A sample that reproduces the USDC/spUSDG 94.5% market (GOV-392) as one payload contract: its oracle, its creation and its seed. It shows two uses of the same shape:
- **adding a market to an existing vault**, where the payload does the parts that need no vault role;
- **splitting a new vault's deployment** that would go over the per-transaction gas cap, by running this payload first.

The shared helpers are described in [`../../MorphoVaultV2Payloads.md`](../../MorphoVaultV2Payloads.md).

The live market was created on 2026-12-05 by `SpUSDGMarketSeeder` in `spark-spell-pipeline` (`cycles/20261210-xlayer-usdc-vault-onboard-spusdg/market-seed`), in three transactions from spark-ops: deploy, approve USDC and USDG, then `execute()`. Here it is one CREATE2 transaction, preceded by the token transfers that fund the seed.

## What the constructor does

1. **Oracle.** Creates the spUSDG oracle (`convertToAssets`, sample 1e18, salt 0) at `0xAB23…dA2B`, or reuses it if someone created it first. It then checks the oracle with `_checkVaultOracle`.
2. **Market.** If the market has no supply:
   - mints from USDG exactly the spUSDG worth 1.8 USDC by the oracle;
   - creates the market;
   - supplies 1 USDC for `0xdEaD`;
   - posts the spUSDG as collateral;
   - borrows 0.9 USDC, which puts utilization at 90%.

   A market that already has supply is used as it is.
3. **Refund.** Sends what is left of USDC (including the 0.9 USDC borrowed), USDG and spUSDG to `REFUND_RECIPIENT`. This is a placeholder set to spark-ops, which funds the deployment, as the live seeder sent the borrow to its owner.

The payload keeps the borrow position. It holds no role anywhere.

## What it does not do

The vault's caps on the new market are curator changes behind the vault's 7-day timelock. They are submitted, then executed a week later (`CuratorBatch.s.sol` in the pipeline cycle), so they cannot be part of a one-shot payload.

## Limits

Initcode is 6,413 bytes and runtime code is 171 bytes, and gas is far below the cap. `test_fitsTransactionLimits` asserts both limits.

## Run

```bash
forge test --match-path 'src/deployments/20261205-xlayer-spark-spusdg-market/*' -vv
```

```bash
forge script src/deployments/20261205-xlayer-spark-spusdg-market/Deploy.s.sol:Deploy --rpc-url https://rpc.xlayer.tech --broadcast --slow
```

The tests fork X Layer at block 77,734,800, before the live seeder was deployed:
- `test_market` checks the market id against the live `0x723c…a7f9`;
- `test_matchesLiveMarket` switches to block 77,734,950, after the live seeding, and checks that the live oracle has the same code as the one created here;
- `test_thenVaultPayloadSeedsNoMarket` deploys the X Layer USDC vault payload after this one. That payload then seeds no market and needs only its 1 USDC vault seed, which is the split pattern;
- `test_reusesLiveOracleAndMarket` deploys on the later fork. The payload needs no funding and seeds nothing.

`Deploy.funding()` sends 5 USDC and 5 USDG. The payload needs 1 USDC up front, keeps 0.1 USDC net and about 2 USDG, and refunds the rest. `test_fundingUsed` checks this and a margin of at least 2×.

## Differences from the live seeder

- **Transactions.** One transaction instead of three, with no approvals and no `execute()` left callable.
- **Oracle created first by someone else.** The live seeder reverted in that case and would have needed redeploying with another salt. This payload reuses the oracle (`test_oracleCreatedBeforehand`).
- **Seed collateral.** The live seeder posted a fixed 2 USDG, about 45% LTV. Here the collateral is worth exactly 1.8 USDC by the oracle, as for every other payload, 50% LTV.
