// 所有台词都在这里，直接改文字就行。
// 一行台词是 [说话人, 内容]；说话人留空 '' 表示旁白。
// 选项是 { choose: [ { text, love, flag, then: [台词...] } ] }。
// 效果（可以单独一行，也可以写在选项里）：
//   { love: ['me', n] }    小满对"你"的好感，玩家以为在涨的那条（假的）
//   { love: ['zhou', n] }  小满对周野的好感，真正在涨的那条
//   { flag: '名字' }        记一个标记，别的事件可以用它做条件
// 这两个数值玩家看不到。

const NAMES = {
  me: '我', xiaoman: '林小满', zhouye: '周野',
  tingyu: '沈听雨', dazhuang: '陈大壮', suwan: '苏晚',
};

const SLOT_NAMES = ['早上', '下午', '晚上'];
const WEEK = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
const DEMO_DAYS = 7; // 试玩版只做倒数第 30 天到第 24 天（周一到周日）
const RANDOM_CHANCE = 0.3; // 每个时段开始时，撞上随机事件的概率

// 倒数第 30 天是周一，每 7 天一个周期。周一到周五上学。
// ctx = { weekday: 0～6, slot: 0～2, left: 倒数第几天 }
const isSchoolTime = (c) => c.weekday < 5 && c.slot < 2;

// 此刻能去的地方（地图里的地点栏就是这份）。open 返回 false 就去不了。
const PLACES = [
  { label: '教室', map: 'classroom', open: isSchoolTime },
  { label: '走廊', map: 'corridor', open: isSchoolTime },
  { label: '图书馆', map: 'library', open: isSchoolTime },
  { label: '天台', map: 'rooftop', open: isSchoolTime },
  { label: '操场', map: 'playground', open: isSchoolTime },
  { label: '食堂', map: 'cafeteria', open: isSchoolTime },
  { label: '放学路上', map: 'road', open: (c) => !(c.weekday < 5 && c.slot === 0) },
  { label: '商场', map: 'mall', open: (c) => !(c.weekday < 5 && c.slot === 0) && !(c.slot === 2 && c.left % 4 === 0) },
  { label: '自己的房间', map: 'bedroom', open: (c) => !(c.weekday < 5 && c.slot === 0) },
];

// 每个时段开始时，主角在哪。上学日：早上、下午在学校，晚上刚到家。周末：上午在家，下午逛商场，晚上在家。
const defaultPlace = (weekday, slot) => (weekday < 5 ? ['classroom', 'classroom', 'bedroom'] : ['bedroom', 'mall', 'bedroom'])[slot];

// 上学日早上，各人待在哪。和他们说话只有闲聊，不消耗时间。
const DAY_HOME = { xiaoman: 'classroom', zhouye: 'classroom', tingyu: 'library', dazhuang: 'playground', suwan: 'corridor' };
const CHAT = {
  xiaoman: ['早呀。数学卷子别忘了交。', '黑板上的字，我一会儿还要重写一遍。', '下午？看心情吧。有时候我会去商场透透气。今天食堂好像有新饮料。'],
  zhouye: ['后排的视野最好，什么都能看见。', '今天放学去天台？风大，适合一个人发呆。', '别问，问就是闲得慌。'],
  tingyu: ['嘘，这里是图书馆。', '放学后我一般都在这儿。', '……你有事吗？没事的话，我继续看书了。'],
  dazhuang: ['喂！放学后来操场投几个球？我一直在。', '别看我脚，没事，小伤。', '毕业前能打一场就够本了。'],
  suwan: ['等等等等，我要迟到了！', '放学后我要去画画，别挡我的路！', '颜料又蹭到袖子上了……'],
};

// 事件。字段：
//   map / slots   在哪个地点、哪些时段（0 早上 1 下午 2 晚上）。地点此刻没开放（比如周末的学校）就不会发生
//   from / to     从倒数第几天到倒数第几天（from 30, to 26 就是 30～26 天）
//   cast          出现的人，和他们说话触发；obj 是地图上某个物件的 id，查看它触发
//   rel           相处次数要求，例如 { zhouye: 2 }；gain 是播完后哪些人相处次数 +1
//   after / flag  要先发生过某事件 / 要有某标记
//   auto          一进到那一天那个时段就自动播放，不消耗时间
//   free          播完不消耗时段（默认消耗）
//   random        时段开始时有一定概率自动触发（把主角送到事件发生的地方），播完不消耗时段，玩家留在那里继续
const EVENTS = [
  // ---------- 固定剧情日 ----------
  {
    id: 'd30', auto: true, map: 'classroom', slots: [0], from: 30, to: 30,
    script: [
      ['', '黑板右上角写着：距离毕业还有 30 天。'],
      ['', '字是班长林小满写的。她每天早上都会重写一遍。'],
      ['zhouye', '又偷看班长？眼珠子收一收，掉地上了。'],
      ['me', '我看黑板。'],
      ['zhouye', '行，黑板今天扎了马尾。'],
      ['zhouye', '说正经的。她最近嗓子不舒服，昨天自习咳了好几次。你要请她喝东西，别点冰的。'],
      ['me', '你怎么知道？'],
      ['zhouye', '我坐后排，闲得慌。'],
      { flag: 'tipHot' },
      ['xiaoman', '早呀。数学卷子写完了没？下午要收。'],
      ['me', '写了一半。'],
      ['xiaoman', '那就是没写。快点，我帮你拖到最后一个收。'],
      ['', '（早上和下午默认在学校，晚上回家。想去别处、找某个人，按 M 打开地图。右上角的"时间"（T 键）可以结束当前时段。）'],
    ],
  },
  {
    id: 'd27', auto: true, map: 'classroom', slots: [0], from: 27, to: 27,
    script: [
      ['', '距离毕业还有 27 天。'],
      ['', '班主任发了志愿意向表。林小满的那张，早就填满了。'],
      ['me', '你志愿都填好了？'],
      ['xiaoman', '嗯，我妈填的。本地，师范。挺好的。'],
      ['', '她说"挺好的"的时候，在把笔帽拔下来又按回去。'],
      ['', '后排的周野把笔转了一整节课，一次都没有掉。'],
    ],
  },

  // ---------- 林小满 ----------
  {
    id: 'x_board', map: 'classroom', slots: [1], from: 30, to: 24, cast: ['xiaoman'], gain: ['xiaoman'],
    script: [
      ['xiaoman', '你来得正好，帮我把黑板右下角擦一下，我够不着。'],
      ['', '你们并排擦了一会儿黑板。粉笔灰落在她的袖口上。'],
      ['xiaoman', '周野又在后面笑。他肯定在想，班长连黑板都擦不干净。'],
      ['me', '他笑你？'],
      ['xiaoman', '笑我才好，他不笑的时候更可怕。'],
      ['', '她说完自己愣了一下，转过去继续擦。'],
      { love: ['zhou', 2] },
    ],
  },
  {
    id: 'x_oden', map: 'road', slots: [2], from: 30, to: 24, cast: ['xiaoman'], gain: ['xiaoman'],
    script: [
      ['', '夜里的放学路。林小满从便利店出来，手里拎着两份关东煮。'],
      ['xiaoman', '哎，你怎么在这儿？'],
      ['xiaoman', '正好。这份给你，另一份是……顺手买的。'],
      ['me', '你还有别人要送？'],
      ['xiaoman', '没有！就是买多了。'],
      ['', '你们并排走了一小段。她说到周野又惹了什么祸，笑了一下，然后低头看手机，又把屏幕按灭了。'],
      { love: ['zhou', 2] },
    ],
  },
  {
    id: 'x_tea', map: 'mall', slots: [1, 2], from: 30, to: 24, cast: ['xiaoman'], flag: 'tipHot', gain: ['xiaoman'],
    script: [
      ['', '商场里，林小满站在奶茶店的菜单前。'],
      ['xiaoman', '喝什么？我请不起太贵的啊。'],
      { choose: [
        { text: '"我请。给你点热的，你嗓子不是不舒服吗。"', love: ['me', 8], then: [
          ['xiaoman', '……你怎么知道？'],
          ['', '她捧着杯子，很久没说话。'],
          ['xiaoman', '我以为没人注意到。'],
        ] },
        { text: '"我请。招牌冰奶茶，两杯。"', then: [
          ['xiaoman', '好呀。'],
          ['', '她笑着接过去，一路上只喝了两口。'],
        ] },
      ] },
    ],
  },
  {
    id: 'x_book', map: 'mall', slots: [1, 2], from: 30, to: 24, cast: ['xiaoman'], flag: 'tipBook', gain: ['xiaoman'],
    spots: { xiaoman: { x: 10, y: 3.2 } },
    script: [
      ['', '书店里，林小满在教辅区转了一圈，又转回了最里面的书架。'],
      { choose: [
        { text: '从最里面抽出那本灯塔摄影集递给她。', love: ['me', 10], then: [
          ['xiaoman', '你……'],
          ['', '她抱着那本书蹲在地上，一页一页看。'],
          ['xiaoman', '这个地方，坐火车要两天。'],
        ] },
        { text: '帮她挑练习册。', then: [
          ['xiaoman', '这本好，解析详细。谢啦。'],
          ['', '经过最里面那排书架时，她慢了半步。'],
        ] },
      ] },
    ],
  },
  {
    id: 'x_far', map: 'road', slots: [2], from: 30, to: 24, cast: ['xiaoman'], rel: { xiaoman: 3 }, after: 'x_oden', gain: ['xiaoman'],
    script: [
      ['xiaoman', '你说，火车坐两天，能到哪儿？'],
      ['me', '……很远的地方吧。'],
      ['xiaoman', '我其实有点想去外地。'],
      ['xiaoman', '我是说，想想而已。'],
      { choose: [
        { text: '"外地挺累的，本地也挺好。"', then: [
          ['xiaoman', '嗯，你说得对。挺好的。'],
          ['', '她又说了一遍"挺好的"。'],
        ] },
        { text: '"哦。"', then: [
          ['', '你不知道该接什么。她等了一会儿，笑了笑。'],
          ['xiaoman', '我乱说的，别当真。'],
        ] },
      ] },
      { love: ['zhou', 3] },
    ],
  },

  // ---------- 周野 ----------
  {
    id: 'z_tip', map: 'rooftop', slots: [1], from: 30, to: 24, cast: ['zhouye'], gain: ['zhouye'],
    script: [
      ['', '天台上风很大。周野靠在栏杆上，没有嬉皮笑脸。'],
      ['zhouye', '喂，你知道班长上周在书店翻什么吗？'],
      ['me', '五三？'],
      ['zhouye', '一本讲海边灯塔的摄影集。翻了二十分钟，又塞回最里面了。'],
      ['zhouye', '你要是去书店，拿给她。别说是我讲的。'],
      { flag: 'tipBook' },
    ],
  },
  {
    id: 'z_candy', map: 'road', slots: [2], from: 30, to: 24, cast: ['zhouye'], gain: ['zhouye'],
    script: [
      ['', '便利店的灯下，周野正在结账。'],
      ['zhouye', '别看，我买给自己的。'],
      ['me', '润喉糖？你嗓子哑了？'],
      ['zhouye', '……最近天干。'],
      ['', '他往口袋里塞的时候，你瞥到了包装："蜂蜜柚子，温和不刺激"。'],
    ],
  },
  {
    id: 'z_note', map: 'rooftop', slots: [1], from: 30, to: 24, cast: ['zhouye'], rel: { zhouye: 2 }, after: 'z_tip', gain: ['zhouye'],
    script: [
      ['', '周野靠在栏杆上，一本旧本子摊在膝盖上。你走近时，他合上了它。'],
      ['me', '你在写什么？'],
      ['zhouye', '练字。'],
      ['me', '你什么时候练过字。'],
      ['zhouye', '从刚才开始。'],
      ['', '合上之前，你瞥到一行字："她说：想看海。"'],
      ['zhouye', '看什么看，作业！'],
    ],
  },
  {
    id: 'z_like', map: 'road', slots: [2], from: 30, to: 24, cast: ['zhouye'], rel: { zhouye: 3 }, after: 'z_note', gain: ['zhouye'],
    script: [
      ['zhouye', '喂，问你个事。'],
      ['zhouye', '你喜欢她什么？'],
      { choose: [
        { text: '"她……很可爱。"', then: [
          ['zhouye', '嗯。'],
        ] },
        { text: '"我也说不上来。"', then: [
          ['zhouye', '嗯。'],
        ] },
      ] },
      ['', '他没有追问。他从来都不追问。'],
    ],
  },

  // ---------- 三个人 ----------
  {
    id: 'both_drink', map: 'cafeteria', slots: [1], from: 30, to: 24, cast: ['xiaoman', 'zhouye'], rel: { xiaoman: 1, zhouye: 1 }, gain: ['xiaoman', 'zhouye'],
    script: [
      ['zhouye', '三杯。班长那杯热的，我那杯加双份珍珠，他买单。'],
      ['me', '凭什么？'],
      ['zhouye', '凭我给你面子，肯来当电灯泡。'],
      ['xiaoman', '为什么我的是热的？'],
      ['zhouye', '你那破锣嗓子，还想喝冰的？'],
      ['', '林小满追着他打了半条走廊。你很少见她笑得这么大声。'],
      { love: ['me', 15] },
      { love: ['zhou', 3] },
    ],
  },

  {
    id: 'both_book', map: 'mall', slots: [1, 2], from: 30, to: 24, cast: ['xiaoman', 'zhouye'], flag: 'tipBook', after: 'both_drink', rel: { xiaoman: 2, zhouye: 2 }, gain: ['xiaoman', 'zhouye'],
    spots: { xiaoman: { x: 10, y: 3.2 }, zhouye: { x: 11.5, y: 3.2 } },
    script: [
      ['', '书店里，林小满直接走向教辅区。'],
      ['', '周野不知从哪里翻出一本灯塔摄影集，啪地拍在她的练习册上。'],
      ['zhouye', '看这个。比那玩意儿好看。'],
      ['xiaoman', '我要买的是练习册。'],
      ['zhouye', '那是你妈要你买的。'],
      ['', '空气停了一下。'],
      ['zhouye', '那你自己想去哪？'],
      ['', '她没有回答。你正在看手机上的打折信息。'],
      ['xiaoman', '……有海的地方。'],
      { love: ['me', 10] },
      { love: ['zhou', 5] },
    ],
  },

  // ---------- 同学 ----------
  {
    id: 't1', map: 'library', slots: [1], from: 30, to: 24, cast: ['tingyu'], gain: ['tingyu'],
    script: [
      ['', '图书馆里很安静。沈听雨在最里面的桌子上，面前摊着一堆资料。'],
      ['', '你路过时，她的笔记本滑到了地上。'],
      { choose: [
        { text: '帮她捡起来。', then: [
          ['', '本子翻开着，夹着一页手绘的图：书脊被一点点修补的步骤。'],
          ['tingyu', '谢谢。……你没看里面吧？'],
          ['me', '没有。'],
          ['tingyu', '嗯。'],
        ] },
        { text: '假装没看见，走开。', then: [
          ['', '你走出几步，听到身后她把本子捡起来、拍了拍灰的声音。'],
        ] },
      ] },
    ],
  },
  {
    id: 't2', map: 'library', slots: [1], from: 30, to: 24, cast: ['tingyu'], rel: { tingyu: 1 }, after: 't1', gain: ['tingyu'],
    script: [
      ['tingyu', '我问你一件事。'],
      ['tingyu', '如果有一件事，你不想让任何人知道，你会告诉谁？'],
      { choose: [
        { text: '"也许会告诉你。"', then: [
          ['tingyu', '……为什么是我？'],
          ['me', '你看起来不会乱说。'],
          ['tingyu', '这倒是。'],
        ] },
        { text: '"想不出来，我好像没有这样的事。"', then: [
          ['tingyu', '那你不累吗？'],
          ['me', '累什么？'],
          ['tingyu', '……没什么。'],
        ] },
      ] },
      ['tingyu', '我不想保送了。我想去学古籍修复。'],
      { choose: [
        { text: '"保送多难得，再想想吧。"', then: [
          ['tingyu', '你说得好像很简单。'],
        ] },
        { text: '"那就去吧。"', then: [
          ['tingyu', '谢谢你没说"再想想"。'],
        ] },
      ] },
      ['', '她说完就低头继续看书，仿佛什么都没有发生过。'],
    ],
  },
  {
    id: 'd1', map: 'playground', slots: [1], from: 30, to: 24, cast: ['dazhuang'], gain: ['dazhuang'],
    script: [
      ['', '操场上只有一个人在投篮。陈大壮的左脚踝缠着厚厚的绷带。'],
      ['dazhuang', '哟，来得正好，帮我捡球！'],
      ['', '你捡了半个小时的球。他一个都没有投进，却越投越开心。'],
      ['dazhuang', '行了，今天就到这儿。你这人，还挺会捡球。'],
    ],
  },
  {
    id: 'd2', map: 'playground', slots: [1], from: 30, to: 24, cast: ['dazhuang'], rel: { dazhuang: 1 }, after: 'd1', gain: ['dazhuang'],
    script: [
      ['', '休息时，你看到他从包里摸出一板药，倒了两粒，干咽下去。'],
      ['dazhuang', '别告诉教练。拜托了。'],
      { choose: [
        { text: '"行，我不说。"', then: [
          ['dazhuang', '好兄弟。我欠你一次。'],
        ] },
        { text: '"你这样会废掉的。"', then: [
          ['dazhuang', '我知道。但这是最后一个赛季了。'],
          ['', '他没再说话，只是继续往篮筐扔球。'],
        ] },
      ] },
    ],
  },
  {
    id: 's1', map: 'corridor', slots: [1], from: 30, to: 24, cast: ['suwan'], gain: ['suwan'],
    script: [
      ['', '走廊尽头，苏晚抱着画板一路小跑，差点撞上你。'],
      ['suwan', '借你橡皮用用！马上还！'],
      ['', '她拿走橡皮，头也不回地冲进了美术室。'],
      ['', '你站在原地，意识到她根本没问是哪一块。'],
    ],
  },
  {
    id: 's2', map: 'corridor', slots: [1], from: 30, to: 24, cast: ['suwan'], rel: { suwan: 1 }, after: 's1', gain: ['suwan'],
    script: [
      ['suwan', '橡皮！还你。……哎，上次说请你吃饭的事，我没忘。'],
      ['me', '我没说过要吃饭。'],
      ['suwan', '都算！下次一定。'],
      ['', '她的指尖沾着蓝色的颜料。说"下次"的时候，她已经在往美术室走了。'],
    ],
  },

  // ---------- 偶发 ----------
  {
    id: 'o_letter', random: true, map: 'classroom', slots: [1], from: 30, to: 24, obj: 'mydesk',
    script: [
      ['', '你的抽屉里有一封信。没有署名。'],
      ['', '信封上写着：给我最喜欢的人。'],
      { choose: [
        { text: '收下，放进书包。', flag: 'letterKept', then: [
          ['', '你把信塞进书包最里层。一整晚，你都在想这是不是写给你的。'],
        ] },
        { text: '放回抽屉。', flag: 'letterLeft', then: [
          ['', '你把它推到抽屉最里面，假装没看见。'],
        ] },
        { text: '交给班主任。', flag: 'letterTurned', then: [
          ['', '班主任看了一眼："没署名？那先放我这儿吧。"'],
          ['', '你走出办公室，莫名觉得有点轻松，又有点可惜。'],
        ] },
      ] },
    ],
  },
  {
    id: 'o_cat', random: true, map: 'road', slots: [1], from: 30, to: 24, obj: 'cat',
    script: [
      ['', '花坛边蹲着一只橘猫，歪着脑袋看你。'],
      { choose: [
        { text: '蹲下来，给它一点火腿肠。', flag: 'catFed', then: [
          ['', '它吃得很香，吃完用头蹭了蹭你的鞋。'],
        ] },
        { text: '看了一会儿，走开。', then: [
          ['', '它没有跟上来。'],
        ] },
      ] },
    ],
  },
  {
    id: 'o_diary', random: true, map: 'bedroom', slots: [2], from: 30, to: 24, obj: 'diary',
    script: [
      ['', '你从书架最下面翻出去年的日记本。'],
      ['', '每一页都写着别人的事：谁借了你的笔，谁想吃什么，谁什么时候生日。'],
      ['', '没有一页，写你自己想要什么。'],
      ['', '你合上日记本，盯着天花板，什么也没想出来。'],
    ],
  },
];

// 没有事件时，查看物件的描述
const FLAVOR = {
  blackboard: [['', '"距离毕业"几个字写得很端正。']],
  birthday: [
    ['', '全班的生日贴纸，按月份排好。'],
    ['', '林小满，6 月。周野，9 月。'],
    ['', '贴得很满，挤得都看不清了。你找了一会儿自己的那一格，没找到。'],
  ],
  mydesk: [['', '你的座位。抽屉里只有几本书。']],
  shelf: [['', '书架上的书很旧，有人在书脊上用铅笔标了号码。']],
  drink: [['', '饮料机里的热饮已经卖完了。']],
  hoop: [['', '篮筐的网被扯破了一角。']],
  fence: [['', '栏杆很高，风吹过来，远处能看到海的方向。']],
  store: [['', '便利店的灯一直亮着。']],
  cat: [['', '橘猫蹲在花坛边，看了你一眼，又闭上了眼睛。']],
  diary: [['', '书架上放着一本旧日记本。']],
  tea: [['', '奶茶店排着队。']],
  books: [['', '书店门口摆着一摞志愿填报指南。']],
  claw: [['', '娃娃机的灯一闪一闪。']],
};
