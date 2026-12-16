# Payout Shop for CC: Tweaked

An Advanced Computer controls the public shop monitor and the private admin monitor. The shop sells stocked items for bank funds, delivers them to an output chest, and reports the new balance to the existing casino leaderboard. The bank computer ID defaults to **6829**.

## Your current setup

`shop_config.lua` is configured with the stock inventory `top` (Binnie machine), output chest `minecraft:ironchest_crystal_698`, shop monitor `monitor_238`, admin monitor `right`, disk drive `drive_83`, speaker `speaker_55`, and bank modem `left`. `casino_1` remains an example ATM name; set it to the name used by your bank.

Plethora interprets `top` as a connection **on the computer**, while transfer targets are resolved from the **stock inventory**. The name alone does not prove that the Crystal Chest is reachable. Before charging the account, the shop checks whether the configured output name appears in the stock inventory's Plethora transfer locations. If not, it rejects the purchase without charging. The Binnie machine and Crystal Chest can each be attached to an active wired modem on the same cable network. If the stock inventory receives a network name, use that name in `stocks` instead of `top`. Both the **bank server and leaderboard computer** must be reachable over the configured Rednet modem `left`.

To diagnose the connection, run `lua` on the computer, then execute `print(textutils.serialize(peripheral.getMethods('top')))` and `print(textutils.serialize(peripheral.call('top', 'getTransferLocations')))`. The latter should include `minecraft:ironchest_crystal_698`. Run `exit()` to leave Lua. The Binnie machine must expose the inventory methods `list`, `size`, `getItemMeta`, and `pushItems`. These checks do not move items.

## Tekkit SMP and CC:Tweaked 1.89

The [Tekkit SMP mod list](https://www.technicpack.net/modpack/tekkit-smp/mods) lists CC:Tweaked **1.89.2** and **Plethora Peripherals 1.2.3**. Plethora provides the necessary [inventory methods](https://plethora.madefor.cc/methods.html). This shop supports Plethora's `getItemMeta`, `list`, `size`, and `pushItems`, as well as newer CC:Tweaked inventories. No modpack update or stock turtles are needed for that setup. A particular server may have different mods or configuration; test the actual build.

An **Iron Chests Crystal Chest** can be used as stock if Plethora detects it through a wired modem. Other compatible large inventories work through the same interface. The shop uses the reported inventory size instead of assuming a fixed number of slots. Plethora metadata and NBT hashes distinguish item variants, including different damage values. Reading many different items can take some time.

## Hardware

- One Advanced Computer behind the wall, two separate Advanced Monitors, and a disk drive. The 5 x 3-block shop monitor uses text scale `0.5` and requires at least **51 x 21 characters**. The 3 x 3-block admin monitor uses the larger scale `1.0` where possible; it falls back to `0.5` if that would provide fewer than 23 x 14 characters. Keep the computer and admin monitor inaccessible to customers.
- At least one connected stock inventory and a separate output chest, such as the configured Crystal Chest. Activate wired modems and connect them with networking cable. Add more stock inventories to `stocks` for larger catalogs. Keep the stock behind the wall.
- A Rednet modem connected to the bank and leaderboard, plus an optional speaker. The disk drive must be accessible. To list connected devices, run `lua` and then `peripheral.getNames()` on the shop computer; use `exit()` to leave Lua. Alternatively, run `peripherals` if available.
- Place the output chest where customers can reach it. It must be **completely empty** before each new purchase. Dedicate it to this shop; no other program or player should alter the stock or output during a purchase.

CC:Tweaked alone cannot put items directly into a player's inventory, so the shop uses the agreed output chest. Standard CC monitors cannot show actual Minecraft item icons; the shop displays names, prices, stock, and colored labels.

## Installation and use

1. Copy `shop.lua`, `shop_config.lua`, `leaderboard_client.lua`, and `startup.lua` into the shop computer's root directory. `startup.lua` starts the shop automatically when the computer turns on. Back up any existing startup file before replacing it.
2. Run `edit shop_config.lua` and check both monitor names, disk drive, speaker, modem, output chest, and stock inventories. Set `atm` to your bank's actual ATM name; `casino_1` is an example. The bank ID is 6829. The shop works without sound if the speaker is absent.
3. Put items in stock, restart the computer, or run `shop`. On the admin monitor, tap **SCAN**. Tap an item, enter its price, and press **OK**. `100000000` means 100 million dollars per item. A price of `0` removes the item from the shop. Choose **COLOR** to set its name color on the customer monitor, then **BACK** to return to the list. Variants with different NBT data are tracked separately. Prices and colors are stored in `/shop_prices` and `/shop_colors`.
4. On the shop monitor, tap **OPEN SHOP** and insert the disk, or insert the disk directly. The drive reads the account ID and immediately ejects the disk. Enter a PIN of at most five digits. Disks inserted during an active session are also ejected; the current session must finish first.
5. Use **+** and **-** beside each item to adjust the cart. Review the total before paying. Items are delivered after the bank confirms the withdrawal. Empty the output chest after purchase. The shop signs the customer out after a successful delivery; another purchase requires a new sign-in.
6. **EXIT**, **CANCEL** on the PIN screen, or 120 seconds of inactivity ends the session and resets the cart and catalog page. Change the timeout in the configuration if needed. Flashing arrows at the bottom point left to the output and right to the disk drive.

The welcome screen displays animated banknotes, roulette chips, a rotating die, and playing cards on a patterned casino background. Its graphics use CC:Tweaked's finer 2x3 drawing pixels and require no image files. Each character cell can display two colors. The catalog uses a single column and shows at least twelve items per page; very long names scroll. Buttons make click sounds, and a purchase plays one of twenty sound tiers according to the total spent.

Items are ordered by their selected color in the catalog, admin list, and cart: **1 Purple, 2 Pink, 3 Red, 4 Orange, 5 Yellow, 6 Green, 7 Blue, 8 White**. Uncolored items use White's position. Items with the same color are sorted by name. Choosing a different color updates the order immediately; the numbered color buttons use the same order.

If an inventory is missing, right-click its wired modem to activate it and check names with `peripheral.getNames()`. In Lua, `peripheral.getMethods("DEVICE_NAME")` lists the methods. Stock requires `list`, `pushItems`, and `getItemMeta` (Plethora) or `getItemDetail` (newer CC:Tweaked); the output requires `list` and `size`. With Plethora, `peripheral.call("DEVICE_NAME", "getTransferLocations")` shows whether the configured output is reachable. Do not move items while performing this check.

## Bank and leaderboard

The implementation uses the `banking` Rednet protocol found in the local bank and casino projects: `bal` signs in and `wit` withdraws funds. `wit` reduces the bank balance; it does **not** transfer the funds to a separate seller account. The bank server and shop must be connected by Rednet. The referenced GitHub repositories were not directly readable when the shop was created, so check the installed bank version with a small test transaction before use.

After a successful sign-in and confirmed withdrawal, the included client sends the balance to the leaderboard without the PIN. A purchase is not a game event and does not change win/loss statistics. Pending messages are stored in `/leaderboard_outbox` and retried when the leaderboard is reachable. If `trustedComputers` is configured there, add the shop computer's ID. The display shows the most recently reported balance; unrelated transactions from unconnected programs are not automatically reflected. Rednet messages are not encrypted or authenticated.

## Open purchase recovery

The shop writes `/shop_open_purchase` before withdrawing funds. If the bank response is uncertain, the computer is interrupted, or delivery is incomplete, the shop stays locked. It does **not** automatically charge the account again, and the lock survives restarts. PINs are not stored in the purchase journal.

1. Preserve and inspect `/shop_open_purchase` and any `.bak` or `.new` files. They contain the account, amount, planned items, and confirmed delivery progress where available.
2. Check the bank balance and bank log, plus the output chest and stock. After a crash during an item transfer, the last saved progress may differ from the actual inventory. Resolve missing items or any necessary refund manually. A missing reply alone does not prove that a withdrawal failed.
3. Only after the purchase has been fully resolved, remove any `/shop_open_purchase`, `/shop_open_purchase.bak`, and `/shop_open_purchase.new` files from the shop computer, then restart the shop. If necessary, update the leaderboard by signing in with the account again.

## Testing

`tests/shop_simulation.lua` simulates both monitor sizes, admin color selection, immediate disk ejection, the five-digit PIN limit, sign-out after purchase or EXIT, price setting, cart changes, withdrawals, delivery, and leaderboard reporting. `tests/test_color_order.lua` checks color priority, the numbered palette, immediate recoloring, and cart order. `SHOP_ANIMATION=1` checks animation and the six separate pips on the rotating die; `SHOP_PAGES=1` checks catalog pagination. `SHOP_WIDE=1` simulates a larger shop monitor, and `SHOP_PLETHORA=1` uses the older Plethora API and separate NBT variants. `SHOP_TIMEOUT=1` tests the lock after an uncertain bank response; `SHOP_UNREACHABLE=1` with `SHOP_PLETHORA=1` checks that an unreachable output is not charged. These tests do not replace a live Minecraft test; start with a test account and small amounts.
