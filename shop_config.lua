-- Namen mit dem Programm `peripherals` am Shopcomputer ermitteln.
return {
  bank = 6829, atm = 'casino_1', modem = 'left',
  shopMonitor = 'monitor_238', adminMonitor = 'right', drive = 'drive_83',
  speaker = 'speaker_55',
  -- Alle Lagerinventare muessen per Wired Modem angeschlossen sein.
  -- Lager: Binnie-Maschine direkt oberhalb des Computers.
  stocks = { 'top' },
  -- Ausgabe: Crystal Chest im Wired-Netz.
  output = 'minecraft:ironchest_crystal_698',
  idleSeconds = 120,
}
