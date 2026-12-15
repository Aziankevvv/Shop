-- Namen mit dem Programm `peripherals` am Shopcomputer ermitteln.
return {
  bank = 6829, atm = 'casino_1', modem = 'back',
  shopMonitor = 'monitor_0', adminMonitor = 'monitor_1', drive = 'drive_0',
  speaker = 'speaker_0',
  -- Alle Lagerinventare muessen per Wired Modem angeschlossen sein.
  stocks = { 'minecraft:chest_0' },
  -- Leere Ausgabetruhe am Wired-Netz, fuer Kunden erreichbar.
  output = 'minecraft:chest_1',
  idleSeconds = 120,
}
