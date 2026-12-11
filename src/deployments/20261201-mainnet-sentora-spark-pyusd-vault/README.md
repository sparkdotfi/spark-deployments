# Sentora x Spark PYUSD Morpho Vault V2: one-shot payload

A sample deployment that reproduces the Sentora x Spark PYUSD vault (GOV-380) as one payload contract. That vault went live on 2026-12-01 through a 126-transaction Foundry script in `spark-spell-pipeline` (`cycles/20261217/morpho-pyusd-vault`). Here the whole deployment is one CREATE2 transaction, preceded by token transfers that fund the seeds. The shared helpers and the step order are described in [`../../MorphoVaultV2Payloads.md`](../../MorphoVaultV2Payloads.md).

## What the constructor does

1. **Markets.** WETH, WBTC, cbBTC (all 86%) and weETH (77%). For each one, the constructor:
   - checks the oracle is factory-made;
   - creates the market if it is missing;
   - seeds it if it has no supply: 1 PYUSD supplied for `0xdEaD`, then 0.9 PYUSD borrowed against 1.8 PYUSD of collateral. All four collaterals are plain tokens, so one loop does this.
2. **Vault and adapter**, with the payload as owner.
3. **Configuration**, while every timelock is 0:
   - the registry and the adapter;
   - two Sentora allocators;
   - a 10% performance fee;
   - a 0.01% force-deallocate penalty;
   - caps of 50M on WETH, WBTC and cbBTC, and 5M on weETH;
   - `maxRate`.
4. **Vault seed and refund:** exactly 1 PYUSD to `0xdEaD`. What is left of PYUSD and the four collaterals goes to `REFUND_RECIPIENT`, a placeholder set to spark-ops.
5. **Locks:** the Sky Atlas timelocks and abdications, 7d and 3d.
6. **Handover:** four sentinels, then the curator Safe, and the Spark proxy as owner.

## Limits

Initcode is 11,431 bytes and runtime code is 549 bytes. Gas is estimated at 11–12M from the pipeline's simulation, under the 16,777,216 cap. `test_fitsTransactionLimits` asserts it.

## Run

```bash
forge test --match-path 'src/deployments/20261201-mainnet-sentora-spark-pyusd-vault/*' -vv
```

```bash
forge script src/deployments/20261201-mainnet-sentora-spark-pyusd-vault/Deploy.s.sol:Deploy --rpc-url mainnet --broadcast --slow
```

The tests fork Ethereum at block 26,539,400, before the live deployment. `Deploy.funding()` sends 5 PYUSD, 0.005 WETH, 15,000 sat each of WBTC and cbBTC, and 0.005 weETH. At that block the payload keeps:
- 1.3 PYUSD net;
- WETH, WBTC and weETH worth exactly 1.8 PYUSD each by their market oracles.

The cbBTC market already has supply, so all of its cbBTC is refunded. `test_fundingUsed` checks these amounts and a margin of at least 3×.

`EthereumSentoraSparkPYUSDVaultPayloadLiveTest` forks at block 26,539,700, after the live vault (`0x5c08…7316`, adapter `0xD26d…3429`) was handed to the Spark Proxy at block 26,539,626. There it deploys the payload, which finds all four markets seeded and keeps only the 1 PYUSD vault seed. `test_matchesLiveVault` then compares every setting, role and cap with the live vault.

`test_liquidityLayerOnboarding` applies what the December 17, 2026 spell does after the handover: 10M PYUSD of deposits refilling at 100M a day, unlimited withdrawals, and at most 3 PYUSD per share. It then deposits and withdraws through the Liquidity Layer controller.

## Differences from the scripted deployment

- **Seed positions.** The seed borrows belong to the payload, not to the deployer EOA. The borrowed PYUSD funds the vault seed, so the deployer pays 1.3 PYUSD net rather than 4 PYUSD gross.
- **Vault address.** It differs from the live one, because its creating owner is the payload.
- **Pre-existing markets.** A market someone else creates or seeds beforehand is used as it is (`test_marketCreatedAndSeededBeforehand`).
