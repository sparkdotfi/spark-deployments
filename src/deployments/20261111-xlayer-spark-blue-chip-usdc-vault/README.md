# Spark Blue Chip USDC Morpho Vault V2 (X Layer): one-shot payload

A sample deployment that reproduces the Spark Blue Chip USDC vault on X Layer (`sparkUSDCbc`, live at `0xDb6C283f8026a2D1D69b90464011baFB0A1090F4`) as one payload contract. The shared helpers and the step order are described in [`../../MorphoVaultV2Payloads.md`](../../MorphoVaultV2Payloads.md).

The live vault reached its current state across three `spark-spell-pipeline` cycles:
- `20261119`: the vault, the adapter, and the spUSDC and xBTC markets;
- `20261203`: the PAU administered agent added as a second allocator;
- `20261210`: the spUSDG oracle, the spUSDG market and its seed, and its 100M caps.

This payload deploys that final state in one CREATE2 transaction, preceded by token transfers that fund the seeds.

## What the constructor does

1. **Oracles.** The constructor creates the spUSDG oracle (`convertToAssets`, sample 1e18), or reuses it if someone created it first. It must land at `ORACLE_SPUSDG`. It then checks all three oracles:
   - spUSDC and spUSDG: vault oracles with no feeds, whose price equals `SCALE * convertToAssets(sample)`;
   - xBTC: Chainlink BTC/USD only, with a scale factor of 1e26.
2. **Markets.** spUSDC (96.5%), xBTC (86%) and spUSDG (94.5%). A market without supply is seeded with 1 USDC supplied for `0xdEaD` and 0.9 USDC borrowed against 1.8 USDC of collateral. The collateral comes from one of two places:
   - spUSDC is minted from USDC, the loan token;
   - spUSDG is minted from USDG.

   In both cases `_mintShares` mints exactly the shares worth 1.8 USDC by the market's oracle.

   At the test block, spUSDC and xBTC already have supply, so only spUSDG is seeded.
3. **Vault and adapter**, with the payload as owner.
4. **Configuration**, while every timelock is 0:
   - the registry and the adapter;
   - the relayer and PAU agent allocators;
   - a 10% performance fee to the spUSDC PAU ALM proxy;
   - caps of 100M on spUSDC, 10M on xBTC and 100M on spUSDG;
   - `maxRate`.

   There is no force-deallocate penalty and no liquidity adapter.
5. **Vault seed and refund:** exactly 1 USDC to `0xdEaD`. What is left of USDC, xBTC, USDG, spUSDC and spUSDG goes to `REFUND_RECIPIENT`.
6. **Locks:** the Sky Atlas timelocks and abdications.
7. **Handover:** the Soter and Spark sentinels, then the curator Safe, and the X Layer executor as owner.

## Hard-coded addresses

These are constants at the top of the payload, because they are not in `spark-address-registry` yet:
- Morpho on X Layer;
- xBTC, spUSDG and the BTC/USD feed;
- the curator and the sentinels;
- the oracles;
- `REFUND_RECIPIENT`, a placeholder set to spark-ops, which funds the deployment.

## Limits

Initcode is 15,074 bytes and runtime code is 549 bytes. Gas should be under the PYUSD payload's: one market seed instead of three, plus one oracle creation. `test_fitsTransactionLimits` asserts the 16,777,216 cap.

Before broadcasting, confirm two things on X Layer:
- its block gas limit, and whether it enforces EIP-7825;
- that the deterministic CREATE2 factory `0x4e59…956C` is deployed there. `Deploy.s.sol` checks this.

## Run

```bash
forge test --match-path 'src/deployments/20261111-xlayer-spark-blue-chip-usdc-vault/*' -vv
```

```bash
forge script src/deployments/20261111-xlayer-spark-blue-chip-usdc-vault/Deploy.s.sol:Deploy --rpc-url https://rpc.xlayer.tech --broadcast --slow
```

The tests fork X Layer at block 77,734,800 through `https://rpc.xlayer.tech`, before the live spUSDG oracle and market were created. `test_matchesLiveVault` compares every timelock, abdication, fee and role setting with the live vault. `Deploy.funding()` sends 10 USDC, 15,000 sat of xBTC and 5 USDG. At that block the payload keeps about 1.1 USDC net and 2 USDG, uses no xBTC, and refunds the rest; `test_fundingUsed` checks this and a margin of at least 2×.

## Differences from the live deployment

- **One transaction instead of three cycles.** The intermediate states never exist.
- **Seed positions.** The spUSDG seed borrow belongs to the payload, not to the Spark proxy.
- **Vault address.** It differs from the live one, because its creating owner is the payload.
- **Liquidity adapter.** None is set. The live vault's allocator set one later, which is an operational step and not part of the deployment.
