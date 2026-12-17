# Exploration skills

The original map menu (`aj`, “魔法”) gets the selected party member's
learned magic and gates the entries by MP and source type (not enemy-target
magic). Its target picker includes living team members for types 20–21
and downed members for type 22; odd types target the group. The effects
and costs below are in the bundled original snapshot's item table.

| Source ID | Skill | MP | Field effect |
|---|---|---:|---|
| 102 | 治疗术 | 3 | +45 HP to one living ally |
| 103 | 回复术 | 6 | +90 HP to one living ally |
| 104 | 圣洁之雨 | 12 | +120 HP to each living ally |
| 107 | 祝福 | 10 | Revive one ally with 20% max HP, rounded down |

The original menu exposes 铁壁 and 水晶墙 too, but its battle entry
(`i` → `m.a(true)`) clears those temporary effects before a fight.
The remake keeps these battle-only rather than offering a useless paid
cast. Field casts that would do nothing also spend no MP. Recovery is
capped by effective maximum HP; reserves are valid targets. Battle
behavior and save format are unchanged.
