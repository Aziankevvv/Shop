-- Payout shop for CC:Tweaked. Keep the computer and admin monitor private.
local cfg = dofile('shop_config.lua')
local lb = dofile('leaderboard_client.lua')
local pricesPath, colorsPath, journalPath = '/shop_prices', '/shop_colors', '/shop_open_purchase'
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
local itemColors = load(colorsPath, {})
local function locked()
  return fs.exists(journalPath) or fs.exists(journalPath..'.bak') or fs.exists(journalPath..'.new')
end
local shop = assert(peripheral.wrap(cfg.shopMonitor), 'Shopmonitor fehlt')
local admin = assert(peripheral.wrap(cfg.adminMonitor), 'Adminmonitor fehlt')
assert(cfg.shopMonitor ~= cfg.adminMonitor, 'Zwei verschiedene Monitore einstellen')
shop.setTextScale(0.5)
admin.setTextScale(1)
local sw, sh = shop.getSize(); local aw, ah = admin.getSize()
if aw<23 or ah<14 then admin.setTextScale(0.5); aw,ah=admin.getSize() end
assert(sw >= 51 and sh >= 21 and aw >= 23 and ah >= 14, 'Shopmonitor mindestens 51 x 21, Adminmonitor mindestens 23 x 14 Zeichen')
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
local selected, digits, cartPage, adminMode = nil, '', 1, 'price'
local lastTouch, frame, pending, poisoned = os.clock(), false, nil, false
local animFrame=0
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
local function acceptCard()
  local id,name=card(),label()
  local ok=pcall(disk.eject,cfg.drive)
  if not ok then status='Diskettenauswurf fehlgeschlagen'; return end
  if pending or account then status='Sitzung aktiv: Bitte warten'; return end
  if not id then status='Keine gueltige Bankdiskette'; return end
  account,cardLabel,pin=id,name,''
  current='pin'; lastTouch=os.clock(); status='PIN eingeben'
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
-- All customer touch areas are registered as they are drawn, so the layout
-- remains usable on different monitor sizes and on both rows of a button.
local shopHits={}
local function hit(x,y,w,h,action,value)
  shopHits[#shopHits+1]={x=x,y=y,w=w,h=h,action=action,value=value}
end
local function centered(y,s,fg,bg)
  s=tostring(s):sub(1,sw)
  drawText(shop,math.floor((sw-#s)/2)+1,y,s,fg,bg)
end
local function shopButton(x,y,w,h,label,bg,action,value)
  for line=y,y+h-1 do drawText(shop,x,line,string.rep(' ',w),colors.white,bg) end
  label=tostring(label):sub(1,w)
  drawText(shop,x+math.floor((w-#label)/2),y+math.floor((h-1)/2),label,colors.white,bg)
  hit(x,y,w,h,action,value)
end
local function shopFrame(title,subtitle)
  shop.setBackgroundColor(colors.black); shop.clear()
  if current~='welcome' then centered(1,'P A Y O U T   /   '..title,colors.yellow,colors.black) end
  centered(2,subtitle:sub(1,sw-4),colors.lightGray,colors.black)
end
local function directions()
  local arrow=frame and colors.yellow or colors.white
  local left='vv AUSGABE vv'; local right='vv DISKETTE vv'
  local bg=current=='welcome' and colors.gray or colors.black
  drawText(shop,2,sh-3,left,arrow,bg)
  drawText(shop,sw-#right,sh-3,right,arrow,bg)
end
-- CC:Tweaked's 128..159 drawing characters each represent a 2 by 3 pixel
-- mask. Each cell has two colours; a third colour is mapped to the nearer one.
local rgb={['0']={240,240,240},['1']={242,178,51},['2']={229,127,216},['3']={153,178,242},
  ['4']={222,222,108},['5']={127,204,25},['6']={242,178,204},['7']={76,76,76},
  ['8']={153,153,153},['9']={76,153,178},a={178,102,229},b={51,102,204},
  c={127,102,76},d={87,166,78},e={204,76,76},f={17,17,17}}
local function distance(a,b)
  local x,y=rgb[a],rgb[b]
  return (x[1]-y[1])^2+(x[2]-y[2])^2+(x[3]-y[3])^2
end
local function fineArt(x,y,w,h,sample)
  local pixelWidth,pixelHeight=w*2,h*3
  for row=0,h-1 do
    local yy=y+row
    if yy>=1 and yy<=sh then
      local chars,front,back={},{},{}
      for col=0,w-1 do
        local p,counts,order={},{},{}
        for dy=0,2 do for dx=0,1 do
          local c=sample(col*2+dx,row*3+dy,pixelWidth,pixelHeight)
          p[#p+1]=c
          if not counts[c] then counts[c]=0; order[#order+1]=c end
          counts[c]=counts[c]+1
        end end
        table.sort(order,function(a,b) return counts[a]>counts[b] end)
        local bg=order[1]; local fg=order[2] or bg
        for i=1,6 do
          if p[i]~=bg and p[i]~=fg then p[i]=distance(p[i],bg)<=distance(p[i],fg) and bg or fg end
        end
        if p[6]==fg and fg~=bg then fg,bg=bg,fg end
        local mask=0
        for i=1,5 do if p[i]==fg and fg~=bg then mask=mask+2^(i-1) end end
        chars[#chars+1]=fg==bg and ' ' or string.char(128+mask)
        front[#front+1]=fg; back[#back+1]=bg
      end
      shop.setCursorPos(x,yy)
      shop.blit(table.concat(chars),table.concat(front),table.concat(back))
    end
  end
end
local glyphs={
  ['0']={'111','101','101','101','111'}, ['1']={'010','110','010','010','111'},
  ['$']={'010','111','110','011','111'}, ['A']={'010','101','111','101','101'},
}
local function ink(text,x,y,px,py)
  local row=py-y+1
  if row<1 or row>5 then return false end
  local col=px-x
  if col<0 then return false end
  local letter=math.floor(col/4)+1; local part=col%4+1
  if part>3 or letter>#text then return false end
  local glyph=glyphs[text:sub(letter,letter)]
  return glyph and glyph[row]:sub(part,part)=='1' or false
end
local function banknote(x,y,w,h,phase)
  fineArt(x,y,w,h,function(px,py,pw,ph)
    if px==0 or py==0 or px==pw-1 or py==ph-1 then return 'd' end
    if px==2 or py==2 or px==pw-3 or py==ph-3 then return '0' end
    if ink('100',3,4,px,py) or ink('100',pw-14,ph-9,px,py) then return '0' end
    local dx=(px-pw/2)/(pw*0.19); local dy=(py-ph/2)/(ph*0.36)
    local d=dx*dx+dy*dy
    if d<0.50 then
      if ink('$',math.floor(pw/2)-1,math.floor(ph/2)-2,px,py) then return 'd' end
      return '0'
    elseif d<0.75 then return 'd' end
    if ((px+py+phase)%11)==0 then return '0' end
    return ((px+py)%4==0) and 'd' or '5'
  end)
end
local function rouletteChip(x,y,w,h,body,phase)
  fineArt(x,y,w,h,function(px,py,pw,ph)
    local dx=(px-(pw-1)/2)/(pw/2-1); local dy=(py-(ph-1)/2)/(ph/2-1)
    local d=dx*dx+dy*dy
    if d>1 then return '7' end
    if d>0.86 then return 'f' end
    if d>0.55 then return (math.floor((px+py*2+phase)/5)%3==0) and '0' or body end
    if d>0.48 then return '0' end
    if d>0.24 then return body end
    if ink('100',math.floor((pw-11)/2),math.floor((ph-5)/2),px,py) then return 'f' end
    return '0'
  end)
end
local function dice(x,y,w,h,phase)
  local face=({1,3,5,6})[math.floor(phase/2)%4+1]
  fineArt(x,y,w,h,function(px,py,pw,ph)
    if px==0 or py==0 or px==pw-1 or py==ph-1 then return '8' end
    if px==1 or py==1 then return '0' end
    if px==pw-2 or py==ph-2 then return '8' end
    local function dot(a,b) return (px-a)^2+(py-b)^2<=2 end
    local left,right=math.floor(pw*0.27),math.floor(pw*0.73)
    local top,bottom=math.floor(ph*0.27),math.floor(ph*0.73)
    local midX,midY=math.floor(pw/2),math.floor(ph/2)
    local mark=(face%2==1 and dot(midX,midY)) or (face>=3 and (dot(left,top) or dot(right,bottom))) or
      (face>=5 and (dot(right,top) or dot(left,bottom))) or (face==6 and (dot(left,midY) or dot(right,midY)))
    return mark and 'f' or '0'
  end)
end
local function aceCard(x,y,w,h,phase)
  fineArt(x,y,w,h,function(px,py,pw,ph)
    local shift=math.floor(phase/3)%2
    local left,right=3+shift,pw-3
    local top,bottom=1,ph-2
    local behind=px>=1 and px<=pw-6 and py>=2 and py<=ph-1
    if px<left or px>right or py<top or py>bottom then
      if behind then return (px==1 or py==ph-1) and '8' or '3' end
      return '7'
    end
    if px==left or px==right or py==top or py==bottom then return '8' end
    if ink('A',left+1,top+1,px,py) or ink('A',right-3,bottom-5,px,py) then return 'e' end
    local hx=px-math.floor((left+right)/2)
    local hy=py-(math.floor((top+bottom)/2)-2)
    local lobes=(hx-2)^2+hy^2<=4 or (hx+2)^2+hy^2<=4
    local point=hy>=0 and hy<=5 and math.abs(hx)<=5-hy
    if lobes or point then return (math.floor(phase/2)%2==0) and 'e' or '6' end
    return '0'
  end)
end
local function welcomeBackdrop()
  local side=math.min(20,math.floor((sw-27)/2))
  local middle=sw-side*2
  for y=3,sh-1 do
    bar(shop,y,'',colors.gray)
    drawText(shop,side+1,y,string.rep(' ',middle),colors.white,colors.black)
    drawText(shop,1,y,' ',colors.white,colors.purple)
    drawText(shop,sw,y,' ',colors.white,colors.purple)
  end
  -- A patterned casino carpet, with a clear central panel for the controls.
  for y=4,sh-4,2 do
    for x=3,side-1,5 do
      local symbol=((x+y)%4==0) and '+' or '.'
      drawText(shop,x,y,symbol,colors.lightGray,colors.gray)
      drawText(shop,sw-x+1,y,symbol,colors.lightGray,colors.gray)
    end
  end
  return side
end
local function welcomeArt()
  local side=welcomeBackdrop()
  local bounce=animFrame%3
  local noteW=math.min(18,side-1); local noteH=sh>=25 and 6 or 4
  local chipW=math.min(15,side-2); local chipH=sh>=25 and 7 or 5
  banknote(1,4+math.floor(bounce/2),noteW,noteH,animFrame)
  banknote(sw-noteW+1,4+math.floor((2-bounce)/2),noteW,noteH,animFrame+2)
  local chipBase=sh>=25 and 12 or 9
  rouletteChip(2,chipBase+math.floor((2-bounce)/2),chipW,chipH,'e',animFrame)
  rouletteChip(sw-chipW,chipBase+math.floor(bounce/2),chipW,chipH,'b',animFrame+2)
  local freeStart=chipBase+chipH+1; local freeEnd=sh-4
  local decoH=math.min(5,freeEnd-freeStart+1)
  if decoH>=3 then
    local decoY=math.floor((freeStart+freeEnd-decoH+1)/2)
    local diceW=math.min(8,side-2); local cardW=math.min(8,side-2)
    dice(2,decoY,diceW,decoH,animFrame)
    aceCard(sw-cardW,decoY,cardW,decoH,animFrame)
  end
  local logo={
    ' $$$$  $   $  $$$$  $$$$ ',
    ' $     $   $  $  $  $  $ ',
    ' $$$$  $$$$$  $  $  $$$$ ',
    '    $  $   $  $  $  $    ',
    ' $$$$  $   $  $$$$  $    ',
  }
  centered(3,'*  WILLKOMMEN IM PAYOUT  *',colors.lightBlue)
  for i,line in ipairs(logo) do centered(3+i,line,frame and colors.yellow or colors.lime) end
  local slogan=sw>=70 and (frame and '*  DEINE GEWINNE. DEINE AUSWAHL.  *' or '+  DEINE GEWINNE. DEINE AUSWAHL.  +') or '* GEWINNE & PREISE *'
  centered(10,slogan,colors.white)
end
local palette={
  {name='WEISS',value=colors.white}, {name='GELB',value=colors.yellow},
  {name='GRUEN',value=colors.lime}, {name='ROT',value=colors.red},
  {name='BLAU',value=colors.lightBlue}, {name='LILA',value=colors.purple},
  {name='ORANGE',value=colors.orange}, {name='PINK',value=colors.magenta},
}
local function itemColor(k)
  for _,c in ipairs(palette) do if c.value==itemColors[k] then return c.value end end
  return colors.white
end
local function pinLayout()
  local width=math.min(13,math.floor((sw-8)/4))
  local gap=2
  local totalWidth=width*3+gap*2
  local height=2
  local rowGap=sh>=25 and 1 or 0
  local totalHeight=height*4+rowGap*3
  return math.floor((sw-totalWidth)/2)+1, math.floor((sh-totalHeight)/2)+1, width, height, gap, rowGap
end
local function startLayout()
  local w=math.min(29,sw-8)
  return math.floor((sw-w)/2)+1,math.floor(sh*0.61),w,3
end
local function confirmLayout()
  local w=math.min(22,math.floor((sw-7)/2))
  return math.floor((sw-(2*w+2))/2)+1,math.floor(sh*0.62),w,3
end
local function listRowHeight() return sh>=33 and 2 or 1 end
local function pageSize() return math.floor((sh-9)/listRowHeight()) end
local function renderShop()
  shopHits={}
  if current=='welcome' then
    shopFrame('SHOP','DEIN CASINO SHOP  |  TOUCH TO EXPLORE')
    welcomeArt()
    local x,y,w,h=startLayout()
    shopButton(x,y,w,h,'>>  SHOP OEFFNEN  <<',colors.green,'start')
    if y+5<sh then centered(y+5,sw>=70 and 'Diskette einlegen  |  5-stellige PIN' or 'DISKETTE + 5-STELLIGE PIN',colors.lightGray) end
    if y+7<sh then centered(y+7,sw>=70 and 'Entdecken  +  Sammeln  +  Einkaufen' or 'EINKAUFEN & ABHOLEN',colors.lightBlue) end
  elseif current=='wait_card' then
    shopFrame('LOGIN','DISKETTE EINLEGEN')
    centered(math.floor(sh/2)-3,'BANKDISKETTE EINLEGEN',colors.yellow)
    centered(math.floor(sh/2)-1,'Das Laufwerk wirft sie sofort wieder aus.',colors.white)
    centered(math.floor(sh/2)+1,'Danach deine PIN eingeben.',colors.lightBlue)
    local w=19; shopButton(math.floor((sw-w)/2)+1,sh-4,w,2,'ZURUECK',colors.red,'cancel')
  elseif current=='success' then
    shopFrame('DANKE','EINKAUF ABGESCHLOSSEN')
    centered(math.floor(sh/2)-4,'VIELEN DANK FUER DEINEN EINKAUF!',colors.yellow)
    centered(math.floor(sh/2)-2,'<<  ITEMS AUS DER AUSGABE NEHMEN',colors.lime)
    centered(math.floor(sh/2),'Du bist jetzt abgemeldet.',colors.white)
    centered(math.floor(sh/2)+2,'Fuer einen weiteren Einkauf Diskette einlegen.',colors.lightBlue)
    local x,y,w,h=startLayout(); y=math.max(y,math.floor(sh/2)+4)
    if y+h-1>=sh then y=sh-h end
    shopButton(x,y,w,h,'ZUM START',colors.blue,'cancel')
  elseif current=='pin' then
    shopFrame('LOGIN','BANKKARTE')
    centered(4,'BANK PIN EINGEBEN',colors.yellow)
    local slots={}
    for i=1,5 do slots[i]=i<=#pin and '*' or '-' end
    centered(6,table.concat(slots,'  '),colors.white)
    local x,y,w,h,gap,rowGap=pinLayout()
    local keys={'1','2','3','4','5','6','7','8','9','C','0','OK'}
    for i,k in ipairs(keys) do
      local col=(i-1)%3; local row=math.floor((i-1)/3)
      shopButton(x+col*(w+gap),y+row*(h+rowGap),w,h,k,k=='OK' and colors.green or (k=='C' and colors.red or colors.blue),'pin',k)
    end
    if sh>=25 then centered(sh-5,'C = LOESCHEN  |  OK = ANMELDEN',colors.lightGray) end
    local bw=17; shopButton(math.floor((sw-bw)/2)+1,sh-2,bw,2,'ABBRECHEN',colors.red,'cancel')
  elseif current=='confirm' then
    shopFrame('KASSE','BITTE DEINEN WARENKORB PRUEFEN')
    centered(5,'KAUF BESTAETIGEN',colors.yellow)
    centered(8,'GESAMTBETRAG   $'..cash(total()),colors.lime)
    centered(10,'Deine Items liegen danach in der Ausgabetruhe.',colors.lightBlue)
    local x,y,w,h=confirmLayout()
    shopButton(x,y,w,h,'JETZT KAUFEN',colors.green,'purchase')
    shopButton(x+w+2,y,w,h,'ZURUECK',colors.red,'back')
  else
    shopFrame(current=='cart' and 'WARENKORB' or 'KATALOG',current=='cart' and 'DEINE AUSWAHL' or 'ANGEBOTE')
    local rows=current=='cart' and cartRows() or offered()
    local p=current=='cart' and cartPage or page
    local perPage=pageSize()
    local pages=math.max(1,math.ceil(#rows/perPage)); p=math.min(p,pages)
    if current=='cart' then cartPage=p else page=p end
    bar(shop,3,'  '..(current=='cart' and 'DEINE AUSWAHL' or 'UNSERE ANGEBOTE')..'   |   SEITE '..p..' / '..pages,colors.blue,colors.white)
    if #rows==0 then centered(6,current=='cart' and 'Dein Warenkorb ist noch leer.' or 'Noch keine Angebote vorhanden.',colors.lightGray) end
    local rowWidth=sw-2
    local controlWidth=math.max(4,math.min(8,math.floor((sw-8)/9)))
    local rowHeight=listRowHeight()
    for i=1,perPage do
      local r=rows[(p-1)*perPage+i]
      if r then
        local q=cart[r.key] or 0
        local x=2; local y=4+(i-1)*rowHeight
        local bg=i%2==0 and colors.gray or colors.black
        local body=rowWidth-(2*controlWidth+2)
        for line=y,y+rowHeight-1 do drawText(shop,x,line,string.rep(' ',rowWidth),colors.white,bg) end
        local amount=current=='cart' and (prices[r.key] or 0)*q or prices[r.key]
        local price='$'..cash(amount)
        local suffix='  '..price..'  x'..q..' ['..r.count..']'
        if #suffix>body-8 then suffix='  '..price..'  x'..q end
        local labelWidth=math.max(1,body-(rowHeight==1 and #suffix or 0))
        local fullLabel='[*] '..r.label
        local offset=0
        if #fullLabel>labelWidth then offset=animFrame % (#fullLabel-labelWidth+1) end
        local shortLabel=fullLabel:sub(offset+1,offset+labelWidth)
        drawText(shop,x,y,shortLabel,itemColor(r.key),bg)
        if rowHeight==1 then drawText(shop,x+body-#suffix,y,suffix,colors.yellow,bg)
        else drawText(shop,x,y+1,suffix:sub(3),colors.yellow,bg) end
        hit(x,y,body,rowHeight,'item',r.key)
        shopButton(x+body+1,y,controlWidth,rowHeight,'-',colors.red,'remove',r.key)
        shopButton(x+body+controlWidth+2,y,controlWidth,rowHeight,'+',colors.green,'add',r.key)
      end
    end
    local shown=math.min(perPage,math.max(0,#rows-(p-1)*perPage))
    local hintY=4+shown*rowHeight+1
    if shown>0 and hintY+2<=sh-6 then
      centered(hintY,'[ + ]  IN DEN KORB    [ - ]  ENTFERNEN',colors.lightBlue)
      centered(hintY+2,'AN DER KASSE ZAHLEN  |  LINKS ABHOLEN',colors.lightGray)
    end
    bar(shop,sh-4,'  KORB $'..cash(total())..'   |   KONTO $'..cash(balance),colors.gray,colors.lime)
    local labels={'< SEITE','SEITE >',current=='cart' and 'ANGEBOTE' or 'KORB','KAUFEN','EXIT'}
    local actions={'prev','next','toggle','checkout','end'}
    local backgrounds={colors.blue,colors.blue,colors.purple,colors.green,colors.red}
    local width=math.floor((sw-6)/5); local start=math.floor((sw-(width*5+4))/2)+1
    for i=1,5 do shopButton(start+(i-1)*(width+1),sh-2,width,2,labels[i],backgrounds[i],actions[i]) end
  end
  directions()
  bar(shop,sh,locked() and '  SHOP GESPERRT: ADMIN PRUEFT BUCHUNG' or ('  '..status),locked() and colors.red or colors.gray)
end
local adminHits={}
local function adminHit(x,y,w,h,action,value)
  adminHits[#adminHits+1]={x=x,y=y,w=w,h=h,action=action,value=value}
end
local function adminButton(x,y,w,h,label,bg,action,value,fg)
  for line=y,y+h-1 do drawText(admin,x,line,string.rep(' ',w),colors.white,bg) end
  label=tostring(label):sub(1,w)
  drawText(admin,x+math.floor((w-#label)/2),y+math.floor((h-1)/2),label,fg or colors.white,bg)
  adminHit(x,y,w,h,action,value)
end
local function adminPageSize() return math.floor((ah-7)/2) end
local function adminKeyLayout()
  local width=math.floor((aw-4)/3)
  return math.floor((aw-(width*3+2))/2)+1,3,width
end
local function adminColorLayout()
  local width=math.floor((aw-3)/2)
  return math.floor((aw-(width*2+1))/2)+1,3,width
end
local function renderAdmin()
  adminHits={}
  admin.setBackgroundColor(colors.black); admin.clear()
  if selected then
    local r=byKey[selected]
    bar(admin,1,' '..(r and r.label or 'ARTIKEL'),colors.black,colors.yellow)
    if adminMode=='color' then
      bar(admin,2,' FARBE IM SHOP',colors.gray,colors.yellow)
      local x,y,w=adminColorLayout()
      for i,c in ipairs(palette) do
        local col=(i-1)%2; local row=math.floor((i-1)/2)
        local label=(itemColors[selected]==c.value and '*' or '')..c.name
        local fg=(c.value==colors.white or c.value==colors.yellow or c.value==colors.lime) and colors.black or colors.white
        adminButton(x+col*(w+1),y+row*2,w,2,label,c.value,'color',c.value,fg)
      end
      local bw=math.min(aw-2,17)
      adminButton(math.floor((aw-bw)/2)+1,ah-3,bw,3,'ZURUECK',colors.blue,'color_back')
    else
      bar(admin,2,' PREIS $'..(digits=='' and '0' or cash(tonumber(digits))),colors.gray,colors.yellow)
      local x,y,w=adminKeyLayout()
      local keys={'1','2','3','4','5','6','7','8','9','C','0','OK'}
      for i,k in ipairs(keys) do
        local col=(i-1)%3; local row=math.floor((i-1)/3)
        adminButton(x+col*(w+1),y+row*2,w,2,k,k=='OK' and colors.green or (k=='C' and colors.red or colors.blue),'key',k)
      end
      local bw=math.floor((aw-3)/2)
      adminButton(2,ah-3,bw,3,'FARBE',colors.purple,'choose_color')
      adminButton(3+bw,ah-3,bw,3,'ZURUECK',colors.gray,'close')
    end
  else
    bar(admin,1,'  ADMIN / LAGER',colors.black,colors.yellow)
    local perPage=adminPageSize()
    local pages=math.max(1,math.ceil(#catalog/perPage)); apage=math.min(apage,pages)
    bar(admin,2,' ARTIKEL ANTIPPEN',colors.gray,colors.yellow)
    drawText(admin,2,3,'SEITE '..apage..' / '..pages,colors.lightBlue)
    for i=1,perPage do
      local r=catalog[(apage-1)*perPage+i]
      if r then
        local y=4+(i-1)*2; local bg=i%2==0 and colors.gray or colors.black
        for line=y,y+1 do drawText(admin,2,line,string.rep(' ',aw-2),colors.white,bg) end
        drawText(admin,2,y,('[*] '..r.label):sub(1,aw-2),itemColor(r.key),bg)
        drawText(admin,2,y+1,('$'..cash(prices[r.key] or 0)..' ['..r.count..']'):sub(1,aw-2),colors.yellow,bg)
        adminHit(2,y,aw-2,2,'select',r.key)
      end
    end
    local bw=math.floor((aw-4)/3); local x=math.floor((aw-(3*bw+2))/2)+1
    adminButton(x,ah-3,bw,3,'<',colors.blue,'prev')
    adminButton(x+bw+1,ah-3,bw,3,'>',colors.blue,'next')
    adminButton(x+2*(bw+1),ah-3,bw,3,'SCAN',colors.green,'refresh')
  end
  bar(admin,ah,locked() and ' OFFENE BUCHUNG PRUEFEN' or (' '..astatus),locked() and colors.red or colors.gray)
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
  if not account then reset('Bitte neu anmelden'); return end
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
    reset('Vielen Dank! Ware aus der Ausgabe nehmen.'); current='success'
    refresh(); celebrate(amount)
  end)
end
local function shopTouch(x,y)
  if pending then return end
  local action,value
  for _,area in ipairs(shopHits) do
    if x>=area.x and x<area.x+area.w and y>=area.y and y<area.y+area.h then
      action,value=area.action,area.value; break
    end
  end
  if action=='start' then
    if card() then acceptCard() else current='wait_card'; status='Bitte Bankdiskette einlegen' end
  elseif action=='cancel' then
    reset()
  elseif action=='pin' then
    local k=value
    if k=='C' then pin=pin:sub(1,-2)
    elseif k=='OK' and #pin>0 then
      if not account then reset('Bitte neu anmelden'); return end
      local loginAccount=account
      status='Bank wird kontaktiert ...'
      bank('bal',nil,function(ok,result)
        if ok and account==loginAccount and tonumber(result) then balance=tonumber(result); lb.balance(account,cardLabel,balance); current='catalog'; page=1; refresh(); status='Artikel mit + / - auswaehlen'
        else pin=''; status=ok==nil and 'Bank antwortet nicht; Neustart erforderlich' or 'Anmeldung fehlgeschlagen' end
      end)
    elseif k and k~='OK' then
      if #pin<5 then pin=pin..k else status='Maximal 5 Stellen' end
    end
  elseif action=='purchase' then purchase()
  elseif action=='back' then current='cart'
  elseif action=='item' or action=='add' or action=='remove' then
    local r=byKey[value]
    if r then
      local remove=action=='remove' or (action=='item' and current=='cart')
      if remove then cart[value]=math.max(0,(cart[value] or 0)-1)
      elseif (cart[value] or 0)<r.count and total()+(prices[value] or 0)<=MAX then cart[value]=(cart[value] or 0)+1 end
    end
  elseif action=='prev' then
    if current=='cart' then cartPage=math.max(1,cartPage-1) else page=math.max(1,page-1) end
  elseif action=='next' then
    if current=='cart' then cartPage=math.min(math.max(1,math.ceil(#cartRows()/pageSize())),cartPage+1)
    else page=math.min(math.max(1,math.ceil(#offered()/pageSize())),page+1) end
  elseif action=='toggle' then current=current=='cart' and 'catalog' or 'cart'
  elseif action=='checkout' then
    if total()>0 then confirmRevision=priceRevision; confirmTotal=total(); current='confirm' else status='Warenkorb ist leer' end
  elseif action=='end' then
    reset('Abgemeldet. Diskette fuer naechsten Einkauf einlegen.')
  end
end
local function adminTouch(x,y)
  local action,value
  for _,area in ipairs(adminHits) do
    if x>=area.x and x<area.x+area.w and y>=area.y and y<area.y+area.h then
      action,value=area.action,area.value; break
    end
  end
  if action=='select' then
    selected=value; digits=tostring(prices[value] or ''); adminMode='price'; astatus='Preis eingeben'
  elseif action=='key' then
    local k=value
    if k=='C' then digits=digits:sub(1,-2)
    elseif k=='OK' then
      local n=tonumber(digits) or 0
      if n<=MAX then prices[selected]=n>0 and n or nil; save(pricesPath,prices); priceRevision=priceRevision+1; astatus='Preis gespeichert' end
    elseif k and #digits<13 then digits=digits..k end
  elseif action=='choose_color' then adminMode='color'
  elseif action=='color_back' then adminMode='price'
  elseif action=='color' then
    itemColors[selected]=value; save(colorsPath,itemColors); adminMode='price'; astatus='Farbe gespeichert'
  elseif action=='close' then selected=nil; digits=''; adminMode='price'; astatus='Item antippen'
  elseif action=='prev' then apage=math.max(1,apage-1)
  elseif action=='next' then apage=math.min(math.max(1,math.ceil(#catalog/adminPageSize())),apage+1)
  elseif action=='refresh' then refresh(); astatus='Lager aktualisiert'
  end
end
local function main()
  refresh(); local tick=os.startTimer(0.35)
  if card() then acceptCard() end
  while true do
    renderShop(); renderAdmin()
    local ev,a,b,c=os.pullEventRaw()
    if ev=='terminate' then return
    elseif ev=='monitor_touch' then
      lastTouch=os.clock(); tone(8)
      if a==cfg.shopMonitor then shopTouch(b,c) elseif a==cfg.adminMonitor then adminTouch(b,c) end
    elseif ev=='disk' and a==cfg.drive then acceptCard()
    elseif ev=='rednet_message' and pending and a==cfg.bank and c=='banking' and type(b)=='table' and b[1]==pending.kind..'R' and type(b[2])=='boolean' then
      local p=pending; pending=nil; p.callback(b[2],b[3])
    elseif ev=='timer' and pending and a==pending.timer then
      local p=pending; pending=nil; poisoned=true; p.callback(nil,'timeout')
    elseif ev=='timer' and a==tick then
      animFrame=(animFrame+1)%3600; frame=math.floor(animFrame/2)%2==1
      tick=os.startTimer(current=='welcome' and 0.35 or 1)
      if not pending and account and os.clock()-lastTouch>=cfg.idleSeconds then reset('Sitzung abgelaufen') end
      if poisoned then status='Bankantwort unklar: Computer neu starten'; if current~='welcome' then reset(status) end end
    end
    if poisoned then pending=nil end
  end
end
parallel.waitForAny(main,lb.worker)
