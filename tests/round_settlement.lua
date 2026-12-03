-- Run from repo root: lua tests/round_settlement.lua [path to PampaJokers.lua]
-- Standalone mocks: no Balatro, no Steamodded, no rendering.
local defs, events, rng_calls, rng, passed = {}, {}, 0, 0.99, 0
SMODS = {INIT = {}, current_mod = {path = ''}, Atlas = function() end,
    Joker = function(def) defs[def.key] = def; return def end}
Card = {set_ability = function() end, calculate_joker = function(self, context, token)
    if token then assert(token == 'forwarded') end
    return context.mock_effect, context.mock_triggered
end}
G = {C = {}, GAME = {probabilities = {normal = 1}, current_round = {hands_played = 0}, blind = {boss = true}},
    jokers = {cards = {}}, hand = {}, play = {}, E_MANAGER = {add_event = function(_, e) events[#events+1] = e end}}
function G.jokers:remove_card(card)
    for i,c in ipairs(self.cards) do if c == card then table.remove(self.cards,i); break end end
    card.area = nil
end
function Event(e) return e end
function localize(v) return v end
function play_sound() end
function pseudorandom() rng_calls = rng_calls + 1; return rng end
local function drain()
    local n = 0
    while #events > 0 do
        n = n + 1; assert(n <= 20, 'mock event queue failed to terminate')
        assert(table.remove(events, 1).func() == true, 'event must finish')
    end
    return n
end
local function clone(t) if type(t) ~= 'table' then return t end; local c = {}; for k,v in pairs(t) do c[k]=clone(v) end; return c end
local function new(key)
    local d = assert(defs[key], key)
    local c = {ability = {set='Joker', name=d.name, extra=clone(d.config.extra)}, area=G.jokers,
        T={}, states={drag={}}, children={center={pinch={}}}, juice_up=function() end,
        remove=function(self) self.removals=(self.removals or 0)+1 end}
    return d,c
end
local function test(name, f) events={}; G.jokers.cards={}; rng_calls=0; rng=0.99; f(); passed=passed+1; print('PASS '..name) end
local function round_contexts()
    return {{end_of_round=true, individual=true, cardarea=G.hand},
        {end_of_round=true, repetition=true, cardarea=G.hand}, {end_of_round=true, blueprint=1},
        {end_of_round=true, retrigger_joker=true}, {end_of_round=true, retrigger_joker_check=true},
        {end_of_round=true, main_eval=false}}
end
dofile(arg[1] or 'PampaJokers.lua')
test('upstream trigger-only and effect returns preserved', function()
    local c={ability={set='Joker', name='Other'}}
    local a,b=Card.calculate_joker(c,{mock_triggered=true},'forwarded'); assert(a==nil and b==true)
    local effect={mult=5}; a,b=Card.calculate_joker(c,{mock_effect=effect,mock_triggered=false}); assert(a==effect and b==false)
end)
test('Grand Slam ignores secondary contexts and resets primary', function()
    local d,c=new('open'); c.ability.extra.played_suits={'Hearts'}; c.ability.extra.n_played_suits=1
    for _,ctx in ipairs(round_contexts()) do d.calculate(d,c,ctx); assert(c.ability.extra.n_played_suits==1) end
    d.calculate(d,c,{end_of_round=true,main_eval=true}); assert(c.ability.extra.n_played_suits==0 and #c.ability.extra.played_suits==0)
    c.ability.extra.n_played_suits=2; d.calculate(d,c,{end_of_round=true}); assert(c.ability.extra.n_played_suits==0)
end)
test('Grand Slam unchanged flush scoring and duplicate suit', function()
    local d,c=new('open'); local function score(suit)
        return d.calculate(d,c,{joker_main=true,poker_hands={Flush={true}},scoring_hand={{is_suit=function(_,s) return s==suit end}}}).Xmult_mod
    end
    G.GAME.current_round.hands_played=0; assert(score('Hearts')==1.5)
    G.GAME.current_round.hands_played=1; assert(score('Hearts')==1.5); assert(score('Spades')==2)
    assert(score('ModdedSuit')==2 and #c.ability.extra.played_suits==2)
end)
test('Sliding Joker ignores secondary round contexts', function()
    local d,c=new('sliding'); c.ability.extra.mult=5; c.ability.extra.chips=25
    G.GAME.blind.boss=true
    for _,ctx in ipairs(round_contexts()) do assert(d.calculate(d,c,ctx)==nil); assert(c.ability.extra.mult==5 and c.ability.extra.chips==25) end
    G.GAME.blind.boss=false; assert(d.calculate(d,c,{end_of_round=true})==nil); assert(c.ability.extra.mult==5)
    G.GAME.blind.boss=true; assert(d.calculate(d,c,{end_of_round=true,main_eval=true})); assert(c.ability.extra.mult==0 and c.ability.extra.chips==0)
    d.calculate(d,c,{before=true,poker_hands={['Straight Flush']={true}}}); assert(c.ability.extra.mult==5 and c.ability.extra.chips==25)
end)
test('Pampa survives and pays $10', function()
    local d,c=new('pampa'); G.jokers.cards={c}; for _,ctx in ipairs(round_contexts()) do assert(d.calculate(d,c,ctx)==nil) end
    assert(rng_calls==0); d.calculate(d,c,{end_of_round=true}); assert(rng_calls==1 and not c.ability.extra.pending_destruction)
    assert(d.calc_dollar_bonus(d,c)==10 and drain()==0 and c.area==G.jokers)
end)
test('Pampa pays before one queued removal, duplicate callbacks safe', function()
    local d,c=new('pampa'); G.jokers.cards={c}; rng=0.1
    d.calculate(d,c,{end_of_round=true,main_eval=true}); assert(c.ability.extra.pending_destruction and #events==0)
    d.calculate(d,c,{end_of_round=true,main_eval=true}); assert(rng_calls==1)
    assert(d.calc_dollar_bonus(d,c)==10 and d.calc_dollar_bonus(d,c)==10 and #events==1)
    assert(drain()==2 and c.removals==1 and c.area==nil)
end)
test('Pampa expiring Perishable removes without bonus callback', function()
    local d,c=new('pampa'); G.jokers.cards={c}; rng=0.1; c.ability.perishable=true; c.ability.perish_tally=1
    d.calculate(d,c,{end_of_round=true}); assert(#events==1 and drain()==2 and c.removals==1)
end)
test('Pampa removed externally before queued event', function()
    local d,c=new('pampa'); G.jokers.cards={c}; rng=0.1
    d.calculate(d,c,{end_of_round=true}); d.calc_dollar_bonus(d,c); G.jokers:remove_card(c); c:remove(); assert(drain()==1 and c.removals==1)
end)
test('3776 two copies and red seal have finite repetitions', function()
    local d,a=new('3776'); local _,b=new('3776'); local seven={get_id=function() return 7 end}
    local reps=2 -- initial score + red seal, vanilla collects repetitions before scoring
    for _,c in ipairs({a,b}) do reps=reps+d.calculate(d,c,{repetition=true,cardarea=G.play,other_card=seven}).repetitions end
    assert(reps==4); local total=0
    for i=1,reps do for _,c in ipairs({a,b}) do local v=d.calculate(d,c,{individual=true,cardarea=G.play,other_card=seven}); assert(not v.repetitions); total=total+v.mult end end
    assert(total==48); assert(d.calculate(d,a,{repetition=true,cardarea=G.hand,other_card=seven})==nil)
end)
local function mathurine() return {ability={set='Joker',name='Mathurine',extra={}},pinned=true} end
test('dormant Mathurine moves own instance once', function()
    local a,b=mathurine(),mathurine(); local c={ability={set='Joker',name='Other'},pinned=true}; G.jokers.cards={a,c,b}
    Card.calculate_joker(a,{cardarea=G.jokers,before=true}); Card.calculate_joker(a,{cardarea=G.jokers,after=true});
    Card.calculate_joker(a,{cardarea=G.jokers,before=true,retrigger_joker=true}); Card.calculate_joker(a,{cardarea=G.jokers,after=true});
    assert(#events==1 and drain()==1); assert(G.jokers.cards[1]==c and G.jokers.cards[2]==a and G.jokers.cards[3]==b)
    assert(a.pinned and b.pinned and c.pinned)
end)
test('dormant Mathurine removed before move and copied callback ignored', function()
    local a,b=mathurine(),mathurine(); G.jokers.cards={a,b}; Card.calculate_joker(a,{cardarea=G.jokers,after=true,blueprint=1}); assert(#events==0)
    Card.calculate_joker(a,{cardarea=G.jokers,after=true}); G.jokers:remove_card(a); assert(drain()==1 and G.jokers.cards[1]==b and b.pinned)
end)
print('PASS '..passed..' regression cases')
