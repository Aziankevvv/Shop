-- Find connected device names with `peripherals` on the shop computer.
return {
  bank = 6829, atm = 'casino_1', modem = 'left',
  shopMonitor = 'monitor_238', adminMonitor = 'right', drive = 'drive_83',
  speaker = 'speaker_55',
  -- Stock: Binnie machine exposed through its active wired modem.
  stocks = { 'binniecore:tile_machine_66' },
  -- Output: Crystal Chest on the wired network.
  output = 'minecraft:ironchest_crystal_698',
  idleSeconds = 120,
}
