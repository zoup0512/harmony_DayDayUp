export interface SpokenWord {
  text: string;
  matched: boolean;
}

export interface WordMatch {
  score: number;
  target: SpokenWord[];
  heard: SpokenWord[];
  missing: string[];
  extras: string[];
}

function words(text: string): SpokenWord[] {
  const list = text.replace(/[’‘]/g, "'").match(/[A-Za-z0-9]+(?:'[A-Za-z0-9]+)*/g) ?? [];
  return list.slice(0, 500).map((word: string): SpokenWord => {
    return { text: word, matched: false };
  });
}

// 按最长公共子序列对齐，重复词分别计数。用两侧词数的平均值作分母，兼顾漏读和多读。
export function matchWords(reference: string, transcript: string): WordMatch {
  const target = words(reference);
  const heard = words(transcript);
  const rows = target.length + 1;
  const cols = heard.length + 1;
  const table = new Uint16Array(rows * cols);
  for (let i = 1; i < rows; i++) {
    const value = target[i - 1].text.toLowerCase();
    for (let j = 1; j < cols; j++) {
      const cell = i * cols + j;
      table[cell] = value === heard[j - 1].text.toLowerCase() ?
        1 + table[cell - cols - 1] : Math.max(table[cell - cols], table[cell - 1]);
    }
  }
  let i = target.length;
  let j = heard.length;
  const matched = table[i * cols + j];
  while (i > 0 && j > 0) {
    if (target[i - 1].text.toLowerCase() === heard[j - 1].text.toLowerCase()) {
      target[--i].matched = true;
      heard[--j].matched = true;
    } else if (table[(i - 1) * cols + j] >= table[i * cols + j - 1]) {
      i--;
    } else {
      j--;
    }
  }
  const exact = matched > 0 && matched === target.length && matched === heard.length;
  return {
    score: exact ? 100 : Math.min(99, Math.round(200 * matched / Math.max(1, target.length + heard.length))),
    target: target, heard: heard,
    missing: target.filter((w: SpokenWord): boolean => !w.matched).map((w: SpokenWord): string => w.text),
    extras: heard.filter((w: SpokenWord): boolean => !w.matched).map((w: SpokenWord): string => w.text)
  };
}

export interface SpeakingLine {
  text: string;
  path?: string;
}

export interface SpeakingLesson {
  title: string;
  lines: SpeakingLine[];
}

function lesson(title: string, lines: string[]): SpeakingLesson {
  return {
    title: title,
    lines: lines.map((line: string): SpeakingLine => {
      return { text: line };
    })
  };
}

export const GRADED_ENGLISH: SpeakingLesson[] = [
  lesson('我的小猫', ['Look at my cat!', 'It is white.', 'It can jump.', 'I love my cat.']),
  lesson('我的书包', ['This is my schoolbag.', 'I have two pencils.', 'My ruler is blue.', 'Where is my book?']),
  lesson('一起玩吧', ['What do you like to do?', 'I like to play football.', "Let's play after school.",
    'See you at the playground!']),
  lesson('放学以后', ['I usually walk home with my friends.', 'We talk about our day at school.',
    'Sometimes we stop at the library.', 'What do you do after school?']),
  lesson('周末计划', ["We're going to visit a farm this weekend.", 'My sister wants to feed the rabbits.',
    'I hope we can pick some strawberries.', 'What would you like to do on the farm?']),
  lesson('守护地球', ['Our class started a recycling project last month.', 'We collected bottles instead of throwing them away.',
    'Everyone made something useful from old materials.', 'Small changes can make a big difference.'])
];

export const ROLE_PLAYS: SpeakingLesson[] = [
  lesson('初次见面', ['Hello! What is your name?', "I'm Alex. What's your name?", 'My name is Mia.',
    'Nice to meet you, Mia!', 'Nice to meet you, too!', 'See you tomorrow!']),
  lesson('在水果店', ['Can I help you?', "Yes, I'd like some apples.", 'How many would you like?',
    'Three, please. How much are they?', 'Six yuan, please.', 'Here you are. Thank you!']),
  lesson('在图书馆', ['Excuse me, where can I find books about space?', 'They are near the window.',
    'Can I take this book home?', 'Sure. Do you have a library card?', "Yes, here's my card.",
    'Please bring the book back next Friday.']),
  lesson('约朋友出游', ['What shall we do on Saturday?', 'How about riding our bikes by the river?',
    "That sounds great. What if it rains?", 'We could go to the science museum instead.',
    'When and where shall we meet?', "Let's meet at the bus stop at nine."])
];

export interface SpeakingScene {
  title: string;
  goal: string;
  opening: string;
}

export const SPEAKING_SCENES: SpeakingScene[] = [
  { title: '新同桌', goal: '和新同桌聊聊兴趣爱好', opening: "Hi! I'm Sam, your new classmate. What do you like to do?" },
  { title: '点一份早餐', goal: '向店员点餐并询问价格', opening: 'Good morning! What would you like for breakfast?' },
  { title: '问路', goal: '向公园管理员问路，确认怎么走', opening: 'Welcome to the park! Where would you like to go?' },
  { title: '借一本书', goal: '请图书管理员推荐一本书', opening: 'Hello! What kind of books do you enjoy?' },
  { title: '周末故事', goal: '和朋友聊聊上周末的经历', opening: 'How was your weekend? Did you do anything fun?' }
];
