# -*- coding: utf-8 -*-
"""
gen_stories.py — 扩充剧情内容（美术第七轮）
--------------------------------------------------------------
原来 stories.json 只有 23 条：路边遭遇 9、营地回忆 6、战斗台词 6、角色线 2。
一局 18 段，第二遍就会大量重复看到同一条。

这个脚本负责把内容量补上去，并且**新增带选择的遭遇**（choices 字段）——
这是荣誉系统唯一的数据来源：没有选择，荣誉永远动不了。

产出直接合并进 data/stories.json，保留原有条目不动（按 id 去重）。
"""
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PATH = os.path.join(ROOT, "data", "stories.json")


# ---------------------------------------------------------------------------
# 1. 带选择的路边遭遇（荣誉来源）
# ---------------------------------------------------------------------------
CHOICE_ENCOUNTERS = [
    {
        "id": "road_suburb_well_choice",
        "kind": "explore_encounter",
        "area_id": "suburb",
        "title": "井边的两个人",
        "npc_sprite": "bandit",
        "lines": [
            "一个男人跪在井边，手伸进井口，够不到水面。",
            "他身后站着一个更瘦的人，手里攥着绳子，没动。",
            "男人：拉我一把。就一把。"
        ],
        "choices": [
            {
                "text": "把绳子接过来，拉他上来",
                "honor": 10,
                "reward": "medicine",
                "reward_count": 1,
                "reply": ["他上来后没道谢，只把半块饼塞给你。", "饼是硬的，能咬。"],
            },
            {
                "text": "先问清楚：井里有什么",
                "honor": 4,
                "reward": "",
                "reward_count": 0,
                "reply": ["男人：我儿子。三天了。", "你们三个人一起把绳子放下去。"],
            },
            {
                "text": "抢走绳子——你需要它",
                "honor": -12,
                "reward": "stamina_pill",
                "reward_count": 1,
                "reply": ["瘦子没拦你。他只是看着你走远。", "绳子很好用。你一直没回头看。"],
            },
            {
                "text": "走开，这不关你的事",
                "honor": -4,
                "reply": ["身后有绳子摩擦井沿的声音。", "走了很远还听得见。"],
            },
        ],
    },
    {
        "id": "road_oldtown_bread_choice",
        "kind": "explore_encounter",
        "area_id": "oldtown",
        "title": "半块面包",
        "npc_sprite": "healer",
        "lines": [
            "巷子尽头有人蹲着，面前摆着半块面包。",
            "她抬头看你，把面包往前推了推。",
            "女人：你比我饿。"
        ],
        "choices": [
            {
                "text": "接过面包，分她一半",
                "honor": 8,
                "reward": "medicine",
                "reward_count": 1,
                "reply": ["你们蹲在一起吃。谁都没说话。", "吃完她指了指巷子另一头：那边能过。"],
            },
            {
                "text": "接过面包，全吃了",
                "honor": -6,
                "reply": ["她看着你吃完，然后低下头。", "面包很干。你吃得很急。"],
            },
            {
                "text": "把面包推回去，给她留点干粮",
                "honor": 12,
                "reward": "",
                "reward_count": 0,
                "reply": ["她愣了很久。", "女人：……你会死的，你这样。"],
            },
        ],
    },
    {
        "id": "road_mountain_wounded_choice",
        "kind": "explore_encounter",
        "area_id": "mountain",
        "title": "还没死的人",
        "npc_sprite": "deserter",
        "lines": [
            "路边躺着一个逃兵，腿上的伤口已经发黑。",
            "他看见你，手指动了动。",
            "逃兵：……别管我。走你的。"
        ],
        "choices": [
            {
                "text": "给他包扎，能救多少算多少",
                "honor": 12,
                "reward": "medicine",
                "reward_count": 2,
                "reply": ["你用了最后一点干净布。", "逃兵：往北走。别走大路。"],
            },
            {
                "text": "给他一个痛快",
                "honor": -14,
                "reward": "whetstone",
                "reward_count": 1,
                "reply": ["很快。他没受罪。", "你在他身上找到一块磨刀石，还热着。"],
            },
            {
                "text": "拿走他的东西，人不管",
                "honor": -10,
                "reward": "stamina_pill",
                "reward_count": 1,
                "reply": ["他还有气，看着你翻他的包。", "你没敢看他的眼睛。"],
            },
            {
                "text": "真的走开",
                "honor": -3,
                "reply": ["你没回头。", "山风把后面的声音吹散了。"],
            },
        ],
    },
    {
        "id": "road_ferry_fare_choice",
        "kind": "explore_encounter",
        "area_id": "ferry",
        "title": "船钱",
        "npc_sprite": "thug",
        "lines": [
            "船工把手摊开，掌心朝上。",
            "船工：过河要钱。没钱就等。",
            "你身后还排着两个人。"
        ],
        "choices": [
            {
                "text": "把身上的东西给他",
                "honor": 6,
                "reward": "",
                "reward_count": 0,
                "reply": ["他掂了掂，让开半步。", "船工：上吧。快点。"],
            },
            {
                "text": "威胁他——你赶时间",
                "honor": -10,
                "reward": "",
                "reward_count": 0,
                "reply": ["他退了。你上了船。", "整段水路他都没看你。"],
            },
            {
                "text": "等。排在最后",
                "honor": 3,
                "reward": "medicine",
                "reward_count": 1,
                "reply": ["等了很久。前面的人回头看了你一眼。", "上船时船工塞给你一小包药：算我请。"],
            },
        ],
    },
    {
        "id": "road_farside_trap_choice",
        "kind": "explore_encounter",
        "area_id": "farside",
        "title": "谁埋的夹子",
        "npc_sprite": "ambusher",
        "lines": [
            "沙滩上有一排新翻的土，间隔很规律。",
            "再往前，有个孩子蹲在礁石后面看着这边。",
        ],
        "choices": [
            {
                "text": "拆掉夹子，放那孩子走",
                "honor": 10,
                "reward": "",
                "reward_count": 0,
                "reply": ["孩子跑了，跑得很快。", "你拆了七个夹子，手划破了。"],
            },
            {
                "text": "记下位置，绕过去",
                "honor": 0,
                "reward": "",
                "reward_count": 0,
                "reply": ["你绕开了。孩子还蹲在那里。", "你们互相看了一会儿，谁也没动。"],
            },
            {
                "text": "把夹子重新埋好，更隐蔽",
                "honor": -12,
                "reward": "whetstone",
                "reward_count": 1,
                "reply": ["你埋得很仔细。", "孩子看着你，慢慢往后退。"],
            },
        ],
    },
    {
        "id": "road_home_door_choice",
        "kind": "explore_encounter",
        "area_id": "home",
        "title": "门里的声音",
        "npc_sprite": "bowman",
        "lines": [
            "门关着。里面有孩子在哭，压着嗓子。",
            "门外站着一个人，背对着你，手按在门上。",
            "他：你要进去，先过我。"
        ],
        "choices": [
            {
                "text": "放下武器，先跟他说话",
                "honor": 14,
                "reward": "",
                "reward_count": 0,
                "reply": ["他转过身。眼睛是红的。", "他：……里面是我女儿。你要什么，我都给。"],
            },
            {
                "text": "打过去",
                "honor": -8,
                "reward": "whetstone",
                "reward_count": 1,
                "reply": ["他倒下了，没死。", "门开了。孩子不哭了，只是看着你。"],
            },
            {
                "text": "什么都不做，转身离开",
                "honor": -6,
                "reply": ["身后的哭声越来越远。", "你走了一整夜，没停。"],
            },
        ],
    },
]


# ---------------------------------------------------------------------------
# 2. 普通路边遭遇（无选择，纯氛围）—— 补内容量
# ---------------------------------------------------------------------------
PLAIN_ENCOUNTERS = [
    {
        "id": "road_suburb_shoes2", "kind": "explore_encounter", "area_id": "suburb",
        "title": "一双鞋",
        "lines": ["路中间摆着一双鞋，鞋头朝前。", "鞋里塞着布，像是有人仔细收过。",
                  "你没动它。走过去的时候绕了一步。"],
    },
    {
        "id": "road_suburb_dog", "kind": "explore_encounter", "area_id": "suburb",
        "title": "跟着的狗",
        "lines": ["一条瘦狗跟了你半里地，不远不近。", "你停下它也停。",
                  "后来它拐进一条巷子，没再出来。"],
    },
    {
        "id": "road_oldtown_bell", "kind": "explore_encounter", "area_id": "oldtown",
        "title": "钟",
        "lines": ["钟楼塌了一半，钟还挂着。", "风一吹，它自己响了一声。",
                  "你抬头看，楼上没有人。"],
    },
    {
        "id": "road_oldtown_paint", "kind": "explore_encounter", "area_id": "oldtown",
        "title": "墙上的画",
        "lines": ["墙上有一排粉笔画的小人，手拉手。", "最右边那个被雨水冲淡了。",
                  "你数了数，一共十一个。"],
    },
    {
        "id": "road_mountain_smoke", "kind": "explore_encounter", "area_id": "mountain",
        "title": "远处的烟",
        "lines": ["山坳里有烟，很细，直的。", "那不是营火——营火会散。",
                  "你看了很久，烟一直没断。"],
    },
    {
        "id": "road_ferry_net", "kind": "explore_encounter", "area_id": "ferry",
        "title": "空网",
        "lines": ["木桩上晾着一张网，破了三个洞。", "补网的人不在。",
                  "网眼里有干掉的鱼鳞，反着光。"],
    },
    {
        "id": "road_farside_letters", "kind": "explore_encounter", "area_id": "farside",
        "title": "信",
        "lines": ["沙里压着一沓信，被潮气泡软了。", "最上面那封没写完，最后一行是个逗号。",
                  "你把它放回原处，用石头压好。"],
    },
    {
        "id": "road_home_light", "kind": "explore_encounter", "area_id": "home",
        "title": "窗里的灯",
        "lines": ["那扇窗亮着，很暗，像快灭了。", "你知道里面有人。",
                  "你也知道，推开门就没有回头路了。"],
    },
]


# ---------------------------------------------------------------------------
# 3. 扎营回忆（补到 12 条）
# ---------------------------------------------------------------------------
MEMORIES = [
    {"id": "memory_suburb_boots", "kind": "camp_memory", "area_id": "suburb",
     "lines": ["你把靴子倒过来，倒出半把沙子。", "沙子是暖的。你攥了一会儿才撒掉。"]},
    {"id": "memory_suburb_rain", "kind": "camp_memory", "area_id": "suburb",
     "lines": ["下雨了。你把斗篷撑在两根树枝上。", "雨点打在布上，声音很密，像有人在数数。"]},
    {"id": "memory_oldtown_window", "kind": "camp_memory", "area_id": "oldtown",
     "lines": ["你靠着墙坐，头顶是一扇没有玻璃的窗。", "有星星。你很久没抬头了。"]},
    {"id": "memory_oldtown_hand", "kind": "camp_memory", "area_id": "oldtown",
     "lines": ["火堆很小，只够烤一只手。", "你烤左手，然后换右手。", "两只手都暖过一次了。"]},
    {"id": "memory_mountain_wind", "kind": "camp_memory", "area_id": "mountain",
     "lines": ["山风整夜没停。", "你把刀抱在怀里，怕它冻住——其实刀不会冻。"]},
    {"id": "memory_ferry_water", "kind": "camp_memory", "area_id": "ferry",
     "lines": ["水声一直在。你听着听着就分不清是水还是呼吸。", "后来你发现是自己的。"]},
    {"id": "memory_farside_salt", "kind": "camp_memory", "area_id": "farside",
     "lines": ["潮水退了。沙地上留下一层白霜一样的盐。", "你舔了一下手指。是咸的，也是苦的。"]},
    {"id": "memory_home_lantern", "kind": "camp_memory", "area_id": "home",
     "lines": ["你把灯芯剪短了一点。", "火苗稳住了。你想，就这样吧，就这样走到最后。"]},
]


# ---------------------------------------------------------------------------
# 4. 战斗台词（补到 12 条）
# ---------------------------------------------------------------------------
BANTERS = [
    {"id": "banter_thug", "kind": "combat_banter", "enemy_type": "thug",
     "lines": ["这块地归我们。绕路，还是躺下？", "别逞强。你手在抖。", "打完这个还有三个。"]},
    {"id": "banter_deserter", "kind": "combat_banter", "enemy_type": "deserter",
     "lines": ["我不是来打你的。我只是没地方去了。", "别逼我。真的。", "我数过了，我这边人多。"]},
    {"id": "banter_bowman", "kind": "combat_banter", "enemy_type": "bowman",
     "lines": ["站住。再走一步我松手。", "风往这边吹。你算错了。", "我瞄的是你下一步。"]},
    {"id": "banter_ambusher", "kind": "combat_banter", "enemy_type": "ambusher",
     "lines": ["你听见了吗？刚才那声。", "已经晚了。", "我在等你走到这儿。"]},
    {"id": "banter_shield", "kind": "combat_banter", "enemy_type": "shield",
     "lines": ["正面来。我不躲。", "绕后面去啊——你试过了，对吧。", "盾后面还有一个人。"]},
    {"id": "banter_bomber", "kind": "combat_banter", "enemy_type": "bomber",
     "lines": ["别过来！真的别过来！", "引信很短。你信不信。", "我一个人换你一条命，值。"]},
    {"id": "banter_healer", "kind": "combat_banter", "enemy_type": "healer",
     "lines": ["我救人不挑。所以他们也护着我。", "你打我没用。我后面还有人。", "放下刀，我给你包扎。"]},
    {"id": "banter_dog", "kind": "combat_banter", "enemy_type": "dog",
     "lines": ["（喉咙里的低吼）", "（它没有后退）"]},
]


# ---------------------------------------------------------------------------
# 5. 角色线（补到 6 条，含最好结局的关键条件）
# ---------------------------------------------------------------------------
ARCS = [
    {
        "id": "story_lin_rescue", "kind": "character_arc", "character": "lin",
        "condition": "好感>=5 且 等级>=3",
        "title": "把她带回来",
        "lines": [
            "林：你听我说。等我出事，别来找我。",
            "你：不行。",
            "林：……那你至少要记得路。从渡口往北，第三个岔口左转。",
            "【玩法后果】解锁最好结局的必要条件：救下林。"
        ],
        "gameplay_effect": "lin_rescued",
    },
    {
        "id": "story_lin_past", "kind": "character_arc", "character": "lin",
        "condition": "好感>=2",
        "title": "她手上那道疤",
        "lines": [
            "林把手缩进袖子里。",
            "林：这个啊。以前不懂事。",
            "你没追问。她松了口气。"
        ],
    },
    {
        "id": "story_ash_echo", "kind": "character_arc", "character": "ash",
        "condition": "好感>=5 且 等级>=3",
        "title": "回声的真名",
        "lines": [
            "灰烬：他一直不肯说自己叫什么。",
            "灰烬：因为他忘了。回声是没有名字的东西。",
            "【玩法后果】精英战开始时会显示对方弱点提示。"
        ],
        "gameplay_effect": "boss_weakness_hint",
    },
    {
        "id": "story_ash_ledger", "kind": "character_arc", "character": "ash",
        "condition": "等级>=2",
        "title": "一本旧账",
        "lines": [
            "灰烬翻着一本册子，纸都脆了。",
            "灰烬：这些名字，我记了二十年。",
            "灰烬：现在只剩我还念得出来。"
        ],
    },
    {
        "id": "story_lin_fire", "kind": "character_arc", "character": "lin",
        "condition": "好感>=4",
        "title": "火是怎么来的",
        "lines": [
            "林：你知道这火为什么一直不灭吗。",
            "林：因为有人在添。一直有人在添。",
            "她说完就去忙别的了，没再看你。"
        ],
    },
    {
        "id": "story_ash_last", "kind": "character_arc", "character": "ash",
        "condition": "好感>=6 且 等级>=4",
        "title": "最后一句",
        "lines": [
            "灰烬：如果哪天你走到最后了。",
            "灰烬：替我看一眼那扇门后面是什么。",
            "灰烬：我走不动了。"
        ],
    },
]


def main():
    with open(PATH, "r", encoding="utf-8") as f:
        data = json.load(f)

    existing = {s["id"] for s in data["stories"]}
    added = {"explore_encounter": 0, "camp_memory": 0, "combat_banter": 0, "character_arc": 0}

    for group in (CHOICE_ENCOUNTERS, PLAIN_ENCOUNTERS, MEMORIES, BANTERS, ARCS):
        for s in group:
            if s["id"] in existing:
                continue
            data["stories"].append(s)
            existing.add(s["id"])
            added[s["kind"]] = added.get(s["kind"], 0) + 1

    with open(PATH, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
        f.write("\n")

    total = len(data["stories"])
    by_kind = {}
    for s in data["stories"]:
        by_kind[s["kind"]] = by_kind.get(s["kind"], 0) + 1
    print("新增：", added)
    print("总计：%d 条" % total)
    for k, v in sorted(by_kind.items()):
        print("  %-20s %d" % (k, v))
    n_choice = sum(1 for s in data["stories"] if s.get("choices"))
    print("其中带选择的遭遇：%d 条" % n_choice)


if __name__ == "__main__":
    main()
