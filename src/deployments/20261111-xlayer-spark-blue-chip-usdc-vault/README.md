# Spark Blue Chip USDC Morpho Vault V2 (X Layer): one-shot payload

A sample deployment that reproduces the Spark Blue Chip USDC vault on X Layer (`sparkUSDCbc`, live at `0xDb6C283f8026a2D1D69b90464011baFB0A1090F4`) as one payload contract. The live vault was built across three `spark-spell-pipeline` cycles:

- `20261119`: the vault, the adapter, and the spUSDC and xBTC markets;
- `20261203`: the PAU administered agent added as a second allocator;
- `20261210`: the spUSDG oracle, the spUSDG market and its seed, and caps raised to 100M.

This payload deploys the final state in one CREATE2 transaction, preceded by token transfers that fund the seeds.

## What the constructor does

1. **Oracles.** The spUSDG oracle (`convertToAssets`, sample 1e18) is created through the Morpho Chainlink oracle factory if it does not exist yet. The factory deploys with CREATE2 and the address depends only on the inputs and salt, so it must land at `ORACLE_SPUSDG`; if someone created it first, it is reused. All three oracles are then checked against the factory and their inputs:
   - spUSDC and spUSDG: base vault, sample, no feeds, scale factor, and that `price()` equals `SCALE * convertToAssets(sample)`;
   - xBTC: Chainlink BTC/USD as the only feed, scale factor 1e26.
2. **Markets.** The constructor creates each of the spUSDC (96.5%), xBTC (86%) and spUSDG (94.5%) markets if it is missing, and seeds any market with no supply:
   - supplies 1 USDC on behalf of `0xdEaD`;
   - posts at least 1.8 USDC worth of collateral;
   - borrows 0.9 USDC, for 90% utilization.

   For the vault-token markets, the payload is funded with the vault's underlying asset (USDG for spUSDG) and deposits it into the vault to mint the collateral. At the test block, spUSDC and xBTC already have supply, so only spUSDG is seeded.
3. **Vault and adapter.** Created from the Morpho factories with the payload as owner, then configured with every timelock still 0. The configuration covers:
   - the adapter registry and adapter;
   - both allocators;
   - the fee recipients, then a 10% performance fee;
   - the absolute caps, with 100% relative caps;
   - `maxRate`.
4. **Vault seed.** The USDC left over after the market seeds is deposited on behalf of `0xdEaD`. This must be at least `VAULT_SEED_MIN_ASSETS`.
5. **Timelocks and abdications.** These are applied to the adapter, then to the vault, with each contract's own `increaseTimelock` raised last.
6. **Handover.** The payload removes itself as allocator, adds both sentinels, hands the curator role to the 2-of-2 Safe and the owner role to the Spark executor, then checks it holds no role.

## Hard-coded addresses

Morpho on X Layer, the xBTC and spUSDG tokens, the BTC/USD feed, the curator, the sentinels and the oracles are constants at the top of `XLayerSparkBlueChipUSDCVaultConfig`. They are not in `spark-address-registry` yet. Everything else comes from `XLayer.sol`.

## Limits

| Limit | Value | This payload |
|---|---|---|
| Initcode size, EIP-3860 | 49,152 bytes | 15,098 bytes (solc 0.8.34, optimizer 200 runs) |
| Deployed code, EIP-170 | 24,576 bytes | 549 bytes |
| Gas per transaction, EIP-7825 | 16,777,216 | Expected to be under the PYUSD payload's 11–12M: there are three markets, and only one needs seeding. `test_fitsTransactionLimits` asserts it |

Before broadcasting, check its block gas limit and whether it enforces EIP-7825. Neither has been confirmed here.

## Run

```bash
forge test --match-path 'src/deployments/20261111-xlayer-spark-blue-chip-usdc-vault/*' -vv
```

The tests fork X Layer at block 77,734,800 through `https://rpc.xlayer.tech`, before the live spUSDG oracle and market were created. `test_matchesLiveVault` compares every setting with the live vault.

```bash
forge script src/deployments/20261111-xlayer-spark-blue-chip-usdc-vault/Deploy.s.sol:Deploy --rpc-url https://rpc.xlayer.tech --broadcast --slow
```

The deployer needs the tokens `_seedFunding` reports, which `Deploy.s.sol` sums per token. At the test block that is about 1.1 USDC for the vault seed after the spUSDG borrow, plus about 2 USDG for the spUSDG collateral.

## Differences from the live deployment

- **One transaction instead of three cycles.** The intermediate states never exist.
- **Seed positions.** The spUSDG seed borrow belongs to the payload, not to the Spark proxy.
- **Vault address.** It differs from the live one, because its creating owner is the payload.
- **Liquidity adapter.** None is set. The live vault had one set later by its allocator, which is an operational step and not part of the deployment.
- **Force-deallocate penalty.** It is 0, as on the live vault, so the payload skips setting it.
