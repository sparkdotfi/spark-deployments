# Sentora x Spark PYUSD Morpho Vault V2: one-shot payload

A sample deployment that reproduces the Sentora x Spark PYUSD vault (GOV-380) as one payload contract. That vault went live on 2026-12-01 through a 126-transaction Foundry script in `spark-spell-pipeline` (`cycles/20261217/morpho-pyusd-vault`). Here the whole deployment is one CREATE2 transaction, preceded by token transfers that fund the seeds.

## What the constructor does

1. **Markets.** For each of the WETH, WBTC, cbBTC and weETH markets, the constructor first checks the LLTV is enabled and the oracle comes from the Morpho Chainlink oracle factory. It then creates the market if it is missing. If the market has no supply, it seeds it:
   - supplies 1 PYUSD on behalf of `0xdEaD`;
   - posts at least 1.8 PYUSD worth of collateral;
   - borrows 0.9 PYUSD, which puts utilization at 90% so the AdaptiveCurveIrm rate does not decay on an empty market.
2. **Vault and adapter.** It creates both from the Morpho factories, with the payload as owner. The vault address is fixed by the payload address, PYUSD and `VAULT_SALT`.
3. **Configuration.** Every timelock is still 0, so each curator change is a `submit` followed by the call in the same transaction. This step sets:
   - the adapter registry and the adapter;
   - the allocators;
   - the fee recipients, then the fees;
   - the force-deallocate penalty;
   - the absolute caps, and 100% relative caps;
   - `maxRate`.
4. **Vault seed.** The PYUSD left over after the market seeds, exactly `VAULT_SEED_MIN_ASSETS`, is deposited on behalf of `0xdEaD`.
5. **Timelocks and abdications.** The adapter is locked first, then the vault, with each contract's own `increaseTimelock` raised last.
6. **Handover.** The payload removes itself as allocator, adds the sentinels, hands over the curator role and then the owner role, and checks it holds no role.

If any step fails, the whole deployment reverts. A vault cannot be handed over half-configured, and no EOA ever holds a role on it.

## Files

| File | Role |
|---|---|
| `EthereumSentoraSparkPYUSDVaultPayload.sol` | `...Config`: every deployment-specific value (roles, fees, timelocks, markets, seeds, addresses) and the seed funding calculation. `...Payload`: the constructor above |
| `../../MorphoVaultV2PayloadBase.sol` | Reusable helpers: submit-and-execute, cap id data, market create-and-seed, collateral sizing |
| `../../interfaces/IMorphoLike.sol`, `IMorphoVaultV2Like.sol` | Minimal Morpho Blue and Vault V2 interfaces |
| `Deploy.s.sol` | Funds the payload's CREATE2 address from `_seedFunding`, then deploys it |
| `EthereumSentoraSparkPYUSDVaultPayload.t.sol` | Fork tests at Ethereum block 26,539,400, before the live deployment |

For a new vault, copy this folder and change only the `...Config` contract. The rest is the same for any vault with Morpho Blue markets behind a Market V1 adapter V2.

## Limits

| Limit | Value | This payload |
|---|---|---|
| Initcode size, EIP-3860 | 49,152 bytes | 10,861 bytes (solc 0.8.34, optimizer 200 runs) |
| Deployed code, EIP-170 | 24,576 bytes | 549 bytes: only `report()`, because all the logic runs in the constructor |
| Gas per transaction, EIP-7825 | 16,777,216 | about 11–12M, estimated from the pipeline's simulation (`setupMarkets` 1.36M plus `setupVault` 9.46M, plus initcode costs). `test_fitsTransactionLimits` asserts it |

Gas is the binding limit: each market and cap adds gas, and `createVaultV2` alone costs about 4.5M. If a larger vault goes over the cap, split the market creation and seeding into a separate payload deployed first. It needs no role on the vault, so the split keeps the "no EOA holds a role" property.

## Run

```bash
forge test --match-path 'src/deployments/20261201-mainnet-sentora-spark-pyusd-vault/*' -vv
```

```bash
forge script src/deployments/20261201-mainnet-sentora-spark-pyusd-vault/Deploy.s.sol:Deploy --rpc-url mainnet --broadcast --slow
```

The deployer needs the PYUSD and collateral that `_seedFunding` reports. At the test block that is 1.3 PYUSD, plus WETH, WBTC and weETH worth about 2 PYUSD each.

## Differences from the scripted deployment

- **Seed positions.** The seed borrow positions belong to the payload, not the deployer EOA. The borrowed PYUSD funds the vault seed, so the deployer pays 1.3 PYUSD net rather than 4 PYUSD gross.
- **Vault address.** The vault's address differs from the live one, because its creating owner is the payload and not spark-ops.
- **Pre-existing markets.** A market someone else creates or seeds beforehand is used as it is (`test_marketCreatedAndSeededBeforehand`). Front-running a market's creation therefore cannot block the deployment.
