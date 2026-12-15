-- Payout shop for CC:Tweaked. Keep the computer and admin monitor private.
local cfg = dofile('shop_config.lua')
local lb = dofile('leaderboard_client.lua')
local pricesPath, journalPath = '/shop_prices', '/shop_open_purchase'
local MAX = 9000000000000
local function load(path, fallback)
  if not fs.exists(path) and fs.exists(path..'.bak') then fs.move(path..'.bak',path) end
  if not fs.exists(path) then return fallback end
  local f = assert(fs.open(path, 'r')); local s = f.readAll(); f.close()
  local ok, value = pcall(textutils.unserialize, s)
  assert(ok and type(value) == 'table', 'Datei beschaedigt: '..path)
  return value
end
local function save(path, value)
  local f = assert(fs.open(path..'.new', 'w')); f.write(textutils.serialize(value)); f.close()
  if fs.exists(path..'.bak') then fs.delete(path..'.bak') end
  if fs.exists(path) then fs.move(path, path..'.bak') end
  fs.move(path..'.new', path)
end
local function clearJournal()
  if fs.exists(journalPath..'.bak') then fs.delete(journalPath..'.bak') end
  if fs.exists(journalPath..'.new') then fs.delete(journalPath..'.new') end
  if fs.exists(journalPath) then fs.delete(journalPath) end
end
local prices = load(pricesPath, {})
local function locked()
  return fs.exists(journalPath) or fs.exists(journalPath..'.bak') or fs.exists(journalPath..'.new')
end
local shop = assert(peripheral.wrap(cfg.shopMonitor), 'Shopmonitor fehlt')
local admin = assert(peripheral.wrap(cfg.adminMonitor), 'Adminmonitor fehlt')
assert(cfg.shopMonitor ~= cfg.adminMonitor, 'Zwei verschiedene Monitore einstellen')
shop.setTextScale(0.5); admin.setTextScale(0.5)
local sw, sh = shop.getSize(); local aw, ah = admin.getSize()
assert(sw >= 51 and sh >= 21 and aw >= 51 and ah >= 21, 'Beide Monitore brauchen mindestens 51 x 21 Zeichen bei Textskalierung 0.5')
assert(type(cfg.output)=='string' and cfg.output~='', 'Ausgabetruhe in shop_config.lua bei output eintragen')
local output = assert(peripheral.wrap(cfg.output), 'Ausgabetruhe fehlt: '..cfg.output)
assert(type(output.list)=='function' and type(output.size)=='function', 'Ausgabetruhe ohne Inventar-API: Plethora und Wired Modems pruefen')
local stockNames={}
for _,name in ipairs(cfg.stocks) do
  local p = assert(peripheral.wrap(name), 'Lager fehlt: '..name)
  assert(not stockNames[name], 'Lager doppelt eingetragen: '..name); stockNames[name]=true
  assert(name ~= cfg.output and type(p.list)=='function' and (type(p.getItemDetail)=='function' or type(p.getItemMeta)=='function') and type(p.pushItems)=='function', 'Lager ohne passende Inventar-API: '..name)
end
assert(peripheral.wrap(cfg.drive), 'Diskettenlaufwerk fehlt')
rednet.open(cfg.modem)
local speaker = peripheral.wrap(cfg.speaker)
local function tone(i)
  if speaker then pcall(speaker.playNote, 'harp', 0.6, math.max(0, math.min(24, i or 8))) end
end
local thresholds={1,10,100,1000,10000,50000,100000,250000,500000,1000000,2500000,5000000,10000000,25000000,50000000,100000000,250000000,500000000,1000000000,10000000000}
local function celebrate(total)
  local level=1
  for i,v in ipairs(thresholds) do if total>=v then level=i end end
  if speaker then
    pcall(speaker.playNote, level>=15 and 'pling' or 'bell', 1, math.min(24,level+3))
    sleep(0.15)
    pcall(speaker.playNote, level>=10 and 'bell' or 'harp', 1, math.min(24,level+5))
    if level>=15 then sleep(0.15); pcall(speaker.playNote, 'pling', 1, 24) end
  end
end
local function cash(n) return string.format('%.0f', n or 0):reverse():gsub('(%d%d%d)', '%1.'):reverse():gsub('^%.','') end
local function key(item, detail, legacy)
  if legacy then
    -- Plethora 1.12 supplies damage and nbtHash, while modern CC uses nbt.
    local damage=detail.damage
    if damage==nil then damage=item.metadata end
    assert(damage~=nil, 'Plethora liefert keinen Item-Metadatenwert fuer '..tostring(item.name))
    return item.name..'|plethora:'..tostring(damage)..':'..tostring(detail.nbtHash or '')
  end
  return item.name..'|'..(item.nbt or '')
end
local function scan()
  local map={}
  for _,name in ipairs(cfg.stocks) do
    local inv=peripheral.wrap(name)
    for slot,item in pairs(inv.list()) do
      local legacy=type(inv.getItemDetail)~='function'
      -- Plethora's list already contains damage and nbtHash, so only fetch
      -- expensive display details once per distinct variant, not per slot.
      local k=key(item,item,legacy); local row=map[k]
      if not row then
        local detail=(legacy and inv.getItemMeta(slot) or inv.getItemDetail(slot))
        assert(type(detail)=='table', 'Artikelmetadaten fehlen in '..name..' Slot '..slot)
        if legacy then assert(key(item,detail,true)==k, 'Artikel waehrend des Scans veraendert') end
        row={key=k, name=item.name, nbt=item.nbt, label=detail.displayName or item.name, count=0, max=detail.maxCount or 64, slots={}}
        map[k]=row
      end
      row.count=row.count+item.count
      row.slots[#row.slots+1]={inv=name, slot=slot, count=item.count}
    end
  end
  local rows={} for _,r in pairs(map) do rows[#rows+1]=r end
  table.sort(rows,function(a,b) if a.label==b.label then return a.key<b.key end return a.label<b.label end)
  return rows, map
end
local catalog, byKey = {}, {}
local cart, current, page, apage = {}, 'welcome', 1, 1
local account, cardLabel, pin, balance = nil, nil, '', nil
local status, astatus = 'Diskette einlegen und START druecken', 'Item antippen, Preis eingeben'
local selected, digits, cartPage = nil, '', 1
local lastTouch, frame, pending, poisoned = os.clock(), false, nil, false
local priceRevision, confirmRevision, confirmTotal = 0, nil, nil
local function refresh() catalog, byKey = scan() end
local function reset(message)
  account, cardLabel, pin, balance = nil,nil,'',nil
  cart, current, page, cartPage = {},'welcome',1,1
  status=message or 'Diskette einlegen und START druecken'
end
local function card()
  local ok, id=pcall(disk.getID,cfg.drive)
  if ok and type(id)=='number' then return id end
end
local function label()
  local ok,s=pcall(disk.getLabel,cfg.drive)
  return ok and type(s)=='string' and s~='' and s or 'Card'
end
local function offered()
  local t={} for _,r in ipairs(catalog) do if type(prices[r.key])=='number' and prices[r.key]>0 then t[#t+1]=r end end return t
end
local function cartRows()
  local t={} for k,n in pairs(cart) do if n>0 and byKey[k] then t[#t+1]=byKey[k] end end
  table.sort(t,function(a,b) return a.label<b.label end); return t
end
local function total()
  local n=0 for k,q in pairs(cart) do n=n+(prices[k] or 0)*q end return n
end
local function drawText(m,x,y,s,fg,bg)
  local w,h=m.getSize(); if y<1 or y>h or x>w then return end
  m.setTextColor(fg or colors.white); m.setBackgroundColor(bg or colors.black); m.setCursorPos(x,y); m.write(tostring(s):sub(1,w-x+1))
end
local function bar(m,y,s,bg,fg)
  local w=m.getSize(); m.setBackgroundColor(bg); m.setTextColor(fg or colors.white); m.setCursorPos(1,y)
  m.write((s..string.rep(' ',w)):sub(1,w))
end
local function btn(m,x,y,w,s,bg)
  drawText(m,x,y,(s..string.rep(' ',w)):sub(1,w),colors.white,bg)
end
local function base(m,title,w,h)
  m.setBackgroundColor(colors.black); m.clear()
  bar(m,1,'  *  '..title..'   *   PAYOUTS  *',frame and colors.purple or colors.blue,colors.white)
  bar(m,2,'  +  *  +     TOUCH & SHOP     +  *  +',colors.gray,colors.yellow)
end
local function keypad(m,caption,display)
  drawText(m,3,4,caption,colors.yellow); drawText(m,3,6,display,colors.white)
  local keys={'1','2','3','4','5','6','7','8','9','C','0','OK'}
  for i,k in ipairs(keys) do local x=3+((i-1)%3)*11; local y=8+math.floor((i-1)/3)*2; btn(m,x,y,9,'   '..k,colors.blue) end
end
local function renderShop()
  base(shop,'SHOP',sw,sh)
  if current=='welcome' then
    drawText(shop,4,6,'WILLKOMMEN IM PAYOUT SHOP',colors.yellow)
    drawText(shop,4,8,'Diskette einlegen und anmelden.',colors.white)
    drawText(shop,4,10,'Artikel auswaehlen und im Warenkorb kaufen.',colors.lightBlue)
    btn(shop,4,14,20,'      START',colors.green)
  elseif current=='pin' then keypad(shop,'BANK PIN EINGEBEN',string.rep('*',#pin))
  elseif current=='confirm' then
    drawText(shop,3,5,'KAUF BESTAETIGEN',colors.yellow)
    drawText(shop,3,7,'Gesamt: $'..cash(total()),colors.white)
    drawText(shop,3,9,'Ware wird in der Ausgabetruhe bereitgestellt.',colors.lightBlue)
    btn(shop,3,13,20,'   JETZT KAUFEN',colors.green); btn(shop,25,13,18,'   ZURUECK',colors.red)
  else
    local rows=current=='cart' and cartRows() or offered()
    local p=current=='cart' and cartPage or page
    local pages=math.max(1,math.ceil(#rows/12)); p=math.min(p,pages)
    if current=='cart' then cartPage=p else page=p end
    drawText(shop,2,3,(current=='cart' and 'WARENKORB: Antippen entfernt 1' or 'ANGEBOTE: Antippen legt 1 hinein')..'  '..p..'/'..pages,colors.yellow)
    for i=1,12 do
      local r=rows[(p-1)*12+i]
      if r then
        local q=cart[r.key] or 0
        local suffix=current=='cart' and (' x'..q..' $'..cash((prices[r.key] or 0)*q)) or (' $'..cash(prices[r.key])..' ['..r.count..']')
        drawText(shop,2,i+3,('[*] '..r.label):sub(1,math.max(4,sw-#suffix-2))..suffix,colors.white, i%2==0 and colors.gray or colors.black)
      end
    end
    drawText(shop,2,17,'Korb: $'..cash(total())..' | Konto: $'..cash(balance),colors.lime)
    btn(shop,2,19,9,'< SEITE',colors.blue); btn(shop,12,19,9,'SEITE >',colors.blue)
    btn(shop,22,19,10,current=='cart' and ' ANGEBOT' or '  KORB',colors.purple)
    btn(shop,33,19,8,' KAUF',colors.green); btn(shop,42,19,9,' ENDE',colors.red)
  end
  bar(shop,sh,locked() and '  SHOP GESPERRT: ADMIN PRUEFT BUCHUNG' or ('  '..status),locked() and colors.red or colors.gray)
end
local function renderAdmin()
  base(admin,'ADMIN',aw,ah)
  if selected then
    local r=byKey[selected]; keypad(admin,'PREIS: '..(r and r.label or selected),digits=='' and '0' or ('$'..cash(tonumber(digits))))
    drawText(admin,3,17,'OK speichert | 0 = aus Shop entfernen',colors.lightBlue)
    btn(admin,36,14,13,' ABBRUCH',colors.red)
  else
    local pages=math.max(1,math.ceil(#catalog/12)); apage=math.min(apage,pages)
    drawText(admin,2,3,'LAGER: Artikel antippen | Seite '..apage..'/'..pages,colors.yellow)
    for i=1,12 do local r=catalog[(apage-1)*12+i]; if r then
      local suffix=' $'..cash(prices[r.key] or 0)..' ['..r.count..']'
      drawText(admin,2,i+3,('[*] '..r.label):sub(1,math.max(4,aw-#suffix-2))..suffix,colors.white,i%2==0 and colors.gray or colors.black)
    end end
    btn(admin,2,19,10,'< SEITE',colors.blue); btn(admin,13,19,10,'SEITE >',colors.blue); btn(admin,25,19,17,' AKTUALISIEREN',colors.green)
  end
  bar(admin,ah,locked() and '  OFFENE BUCHUNG: /shop_open_purchase PRUEFEN' or ('  '..astatus),locked() and colors.red or colors.gray)
end
local function bank(kind, amount, callback)
  if poisoned then callback(nil,'Neustart erforderlich'); return end
  if pending then return end
  local msg=kind=='bal' and {'bal',account,cfg.atm,pin} or {'wit',account,amount,cfg.atm,pin}
  pending={kind=kind, callback=callback, timer=os.startTimer(6)}
  if not rednet.send(cfg.bank,msg,'banking') then local p=pending; pending=nil; poisoned=true; p.callback(nil,'Senden fehlgeschlagen') end
end
local function purchase()
  if locked() then status='Offene Buchung: Admin kontaktieren'; return end
  if not account or card()~=account then reset('Diskette erneut einlegen'); return end
  refresh()
  local rows=cartRows(); local amount=total()
  if confirmRevision~=priceRevision or confirmTotal~=amount then current='cart'; status='Preis geaendert: Bitte erneut pruefen'; return end
  for k,q in pairs(cart) do
    if q>0 and (not byKey[k] or not prices[k]) then current='cart'; status='Artikel nicht mehr verfuegbar'; return end
  end
  if #rows==0 or amount<=0 or amount>MAX then status='Warenkorb oder Summe ungueltig'; return end
  if next(output.list()) then status='Ausgabetruhe erst vollstaendig leeren'; return end
  local plan, outslot={},1
  for _,r in ipairs(rows) do
    local q=cart[r.key]
    if not prices[r.key] or q>r.count then status='Bestand oder Preis hat sich geaendert'; return end
    local left=q
    while left>0 do
      if outslot>output.size() then status='Ausgabetruhe zu klein'; return end
      local limit=math.min(r.max,output.getItemLimit and output.getItemLimit(outslot) or 64); if limit<1 then status='Ungueltige Ausgabetruhe'; return end
      local n=math.min(left,limit); plan[#plan+1]={key=r.key, name=r.label, count=n, output=outslot}; left=left-n; outslot=outslot+1
    end
  end
  -- Plethora resolves transfer names relative to the source inventory. A
  -- side like "top" on the computer is not automatically a valid target.
  local checked={}
  for _,r in ipairs(rows) do
    for _,source in ipairs(r.slots) do
      if not checked[source.inv] then
        local inv=peripheral.wrap(source.inv)
        if type(inv.getItemMeta)=='function' and type(inv.getItemDetail)~='function' then
          if type(inv.getTransferLocations)~='function' then
            status='Ausgabe nicht pruefbar: Admin'; astatus='Kein getTransferLocations: '..source.inv; return
          end
          local ok,locations=pcall(inv.getTransferLocations)
          local found=false
          if ok and type(locations)=='table' then
            for _,location in pairs(locations) do if location==cfg.output then found=true; break end end
          end
          if not found then
            status='Ausgabe nicht erreichbar: Admin'; astatus='Ausgabe '..cfg.output..' nicht Ziel von '..source.inv; return
          end
        end
        checked[source.inv]=true
      end
    end
  end
  if balance and amount>balance then status='Nicht genug Guthaben'; return end
  local j={state='waiting_bank', account=account, name=cardLabel, amount=amount, plan=plan, time=os.epoch('utc')}
  save(journalPath,j)
  status='Bankzahlung laeuft ...'
  bank('wit',amount,function(ok,result)
    if ok==nil then status='Bankantwort unklar: Admin prueft'; return end
    if not ok then clearJournal(); status='Bank lehnt Zahlung ab: '..tostring(result); return end
    j.state='paid'; j.balance=tonumber(result); save(journalPath,j)
    if j.balance then lb.balance(j.account,j.name,j.balance) end
    balance=j.balance
    -- One fresh scan for the whole order: large modded chests may have hundreds of slots.
    local _, available=scan()
    for _,step in ipairs(j.plan) do
      local r=available[step.key]; local left=step.count
      if not r then status='Ware fehlt: Admin prueft'; return end
      for _,source in ipairs(r.slots) do
        if left>0 and source.count>0 then
          j.state='delivering'; j.current=step; j.remaining=left; save(journalPath,j)
          local inv=peripheral.wrap(source.inv)
          local moved=inv.pushItems(cfg.output,source.slot,math.min(left,source.count),step.output)
          moved=moved or 0; source.count=source.count-moved
          left=left-moved; j.remaining=left; save(journalPath,j)
        end
      end
      if left>0 then status='Ausgabe unvollstaendig: Admin prueft'; return end
      j.current=nil; j.remaining=nil; step.delivered=true; save(journalPath,j)
    end
    j.state='complete'; save(journalPath,j); clearJournal()
    cart={}; current='catalog'; page=1; status='Vielen Dank! Ware aus der Truhe nehmen.'
    refresh(); celebrate(amount)
  end)
end
local function keypadHit(x,y)
  if y<8 or y>14 or (y-8)%2~=0 then return end
  local col=math.floor((x-3)/11); if col<0 or col>2 or x<3+col*11 or x>11+col*11 then return end
  local keys={'1','2','3','4','5','6','7','8','9','C','0','OK'}
  return keys[math.floor((y-8)/2)*3+col+1]
end
local function shopTouch(x,y)
  if pending then return end
  if current=='welcome' then
    if y==14 and x>=4 and x<=23 then
      local id=card(); if not id then status='Bitte Bankdiskette einlegen'; return end
      account=id; cardLabel=label(); pin=''; current='pin'; status='PIN eingeben'
    end
  elseif current=='pin' then
    local k=keypadHit(x,y)
    if k=='C' then pin=pin:sub(1,-2)
    elseif k=='OK' and #pin>0 then
      if card()~=account then reset('Diskette fehlt'); return end
      status='Bank wird kontaktiert ...'
      bank('bal',nil,function(ok,result)
        if ok and account and card()==account and tonumber(result) then balance=tonumber(result); lb.balance(account,cardLabel,balance); current='catalog'; page=1; refresh(); status='Artikel antippen'
        else pin=''; status=ok==nil and 'Bank antwortet nicht; Neustart erforderlich' or 'Anmeldung fehlgeschlagen' end
      end)
    elseif k and k~='OK' and #pin<12 then pin=pin..k end
  elseif current=='confirm' then
    if y==13 and x>=3 and x<=22 then purchase() elseif y==13 and x>=25 and x<=42 then current='cart' end
  else
    if y>=4 and y<=15 then
      local rows=current=='cart' and cartRows() or offered(); local p=current=='cart' and cartPage or page
      local r=rows[(p-1)*12+y-3]
      if r then
        if current=='cart' then cart[r.key]=math.max(0,(cart[r.key] or 0)-1)
        elseif (cart[r.key] or 0)<r.count and total()+(prices[r.key] or 0)<=MAX then cart[r.key]=(cart[r.key] or 0)+1 end
      end
    elseif y==19 then
      if x<=10 then if current=='cart' then cartPage=math.max(1,cartPage-1) else page=math.max(1,page-1) end
      elseif x<=20 then if current=='cart' then cartPage=math.min(math.max(1,math.ceil(#cartRows()/12)),cartPage+1) else page=math.min(math.max(1,math.ceil(#offered()/12)),page+1) end
      elseif x<=31 then current=current=='cart' and 'catalog' or 'cart'
      elseif x<=40 then if total()>0 then confirmRevision=priceRevision; confirmTotal=total(); current='confirm' else status='Warenkorb ist leer' end
      else reset(); pcall(disk.eject,cfg.drive) end
    end
  end
end
local function adminTouch(x,y)
  if selected then
    if y==14 and x>=36 then selected=nil; digits=''; return end
    local k=keypadHit(x,y)
    if k=='C' then digits=digits:sub(1,-2)
    elseif k=='OK' then
      local n=tonumber(digits) or 0; if n<=MAX then prices[selected]=n>0 and n or nil; save(pricesPath,prices); priceRevision=priceRevision+1; selected=nil; digits=''; astatus='Preis gespeichert' end
    elseif k and #digits<13 then digits=digits..k end
  elseif y>=4 and y<=15 then
    local r=catalog[(apage-1)*12+y-3]; if r then selected=r.key; digits=tostring(prices[r.key] or '') end
  elseif y==19 then
    if x<=11 then apage=math.max(1,apage-1)
    elseif x<=23 then apage=math.min(math.max(1,math.ceil(#catalog/12)),apage+1)
    elseif x<=42 then refresh(); astatus='Lager aktualisiert' end
  end
end
local function main()
  refresh(); local tick=os.startTimer(1)
  while true do
    renderShop(); renderAdmin()
    local ev,a,b,c=os.pullEventRaw()
    if ev=='terminate' then return
    elseif ev=='monitor_touch' then
      lastTouch=os.clock(); tone(8)
      if a==cfg.shopMonitor then shopTouch(b,c) elseif a==cfg.adminMonitor then adminTouch(b,c) end
    elseif ev=='disk_eject' and a==cfg.drive then if not pending or pending.kind~='wit' then reset('Diskette entnommen') end
    elseif ev=='rednet_message' and pending and a==cfg.bank and c=='banking' and type(b)=='table' and b[1]==pending.kind..'R' and type(b[2])=='boolean' then
      local p=pending; pending=nil; p.callback(b[2],b[3])
    elseif ev=='timer' and pending and a==pending.timer then
      local p=pending; pending=nil; poisoned=true; p.callback(nil,'timeout')
    elseif ev=='timer' and a==tick then
      frame=not frame; tick=os.startTimer(1)
      if not pending and account and card()~=account then reset('Diskette entnommen') end
      if not pending and account and os.clock()-lastTouch>=cfg.idleSeconds then reset('Sitzung abgelaufen'); pcall(disk.eject,cfg.drive) end
      if poisoned then status='Bankantwort unklar: Computer neu starten'; if current~='welcome' then reset(status) end end
    end
    if poisoned then pending=nil end
  end
end
parallel.waitForAny(main,lb.worker)
