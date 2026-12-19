local locale,foot,knight="ruRU","Fante","Cavaliere"
function BlzGetLocale() return locale end
function FourCC(s) return s end
function GetObjectName(id) if id=="hfoo" then return foot else return knight end end
function BlzSetAbilityTooltip() end
function BlzSetAbilityExtendedTooltip() end
dofile("NN/fast/locale.lua")
dcDetect()
assert(dcLang()=="it" and dcText("brush")=="Colore del pennello")
foot,knight="Пехотинец","Рыцарь"
dcDetect()
assert(dcLang()=="ru")
assert(dcText("qCmdTitle")=="Команды" and dcText("qRepTitle")=="Повтори" and dcText("qClsTitle")=="Классика" and dcText("qRaceTitle")=="Гонка" and dcText("qDevTitle")=="Контакты" and dcText("qDevEmail"):find("arturolupertazzi@gmail.com",1,true))
locale="itIT"
dcDetect()
assert(dcLang()=="it")
locale="plPL"
dcDetect()
assert(dcLang()=="en")
assert(dcText("qCmdTitle")=="Commands" and dcText("qRepTitle")=="Repeat" and dcText("qClsTitle")=="Classic" and dcText("qRaceTitle")=="Race" and dcText("qDevTitle")=="Contact" and dcText("qDevGithub"):find("https://github.com/Illeyrocci/DrawContest",1,true))
return "Passed automatic locale detection, Italian resource check and English fallback."
