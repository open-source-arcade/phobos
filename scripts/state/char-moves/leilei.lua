-- 00 = Pursuit
-- 02 = Ankihou
-- 04 = Henkyouki
-- 06 = Senpuubu
-- 08 = Houtengeki
-- 0A = Chireitou
-- 0C = Tenraiha
-- 0E = Chuukadan
-- 10 = Taunt
-- 12 = Not allocated - can crash
return {
    {value = 0x00, name = "Pursuit",    conditions = {}, isReversalMove = true },
    {value = 0x02, name = "Ankihou",    conditions = {}, isReversalMove = true },
    {value = 0x04, name = "Henkyouki",  conditions = {}, isReversalMove = true },
    {value = 0x06, name = "Senpuubu",   conditions = {}, isReversalMove = true },
    {value = 0x08, name = "Houtengeki", conditions = {}, isReversalMove = true },
    {value = 0x0A, name = "Chireitou",  conditions = {}, isReversalMove = true , isEX = true },
    {value = 0x0C, name = "Tenraiha",   conditions = {}, isReversalMove = true , isEX = true },
    {value = 0x0E, name = "Chuukadan",  conditions = {}, isReversalMove = true , isEX = true },
    {value = 0x10, name = "Taunt",      conditions = {}, isReversalMove = true },
}
