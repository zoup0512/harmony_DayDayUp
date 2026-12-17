import { Book, KnowledgePoint, Unit } from '../models/Types';
import { AssetDownloader } from '../services/AssetDownloader';
import { DataLoader } from '../services/DataLoader';

export interface WritingTopic {
  title: string;
  guide: string;
  source: string;
  genre: string;
}

function prompt(unit: number, title: string, genre: string, guide: string): WritingTopic {
  return { title: title, genre: genre, guide: guide, source: '常见习作 · 第' + unit + '单元' };
}

// 按统编教材常见习作提供起笔提示，和本机教材提取的知识点分开标注。
function starterTopics(grade: number, upper: boolean): WritingTopic[] {
  if (grade === 1) {
    return upper ? [
      { title: '我会介绍自己', genre: '写人', guide: '用两三句话说说自己的爱好和最拿手的事。', source: '写话练习' },
      { title: '我的文具盒', genre: '状物', guide: '说一说文具盒的颜色和里面住着的文具。', source: '写话练习' }
    ] : [
      { title: '春天来了', genre: '写景', guide: '观察一棵树或一丛花，写写你发现的变化。', source: '写话练习' },
      { title: '快乐的课间', genre: '记事', guide: '写清课间在哪里、和谁一起、做了什么。', source: '写话练习' }
    ];
  }
  if (grade === 2) {
    return upper ? [
      { title: '我喜爱的玩具', genre: '状物', guide: '写清它的样子和玩法，说说你喜欢它的原因。', source: '写话练习' },
      { title: '留言条', genre: '不限', guide: '写明给谁留言、要告诉对方什么事，并写上署名和日期。', source: '写话练习' }
    ] : [
      { title: '我的好朋友', genre: '写人', guide: '写写好朋友的样子和你们经常一起做的事。', source: '写话练习' },
      { title: '想养的小动物', genre: '状物', guide: '你想养什么小动物？试着把理由写清楚。', source: '写话练习' }
    ];
  }
  if (grade === 3 && upper) {
    return [
      prompt(1, '猜猜他是谁', '写人', '选一位同学，抓住外貌、动作或说话方式的特点来写，先别说出名字。'),
      prompt(2, '写日记', '日记', '在开头写明日期、星期和天气，记下今天印象最深的一件事和自己的感受。'),
      prompt(3, '我来编童话', '想象', '选一个有心愿的角色，想想它在什么地方遇到了什么难题，最后怎样解决。'),
      prompt(4, '续写故事', '想象', '接着课本里的生日故事写下去。想想同学们会怎样为李晓明过生日。'),
      prompt(5, '我们眼中的缤纷世界', '状物', '选择最近观察过的一件事物或一处场景，写出最有意思的新发现。'),
      prompt(6, '这儿真美', '写景', '选一处熟悉的地方，围绕一个意思，按观察顺序写出景物的特点。'),
      prompt(7, '我有一个想法', '记事', '说说生活中引起你注意的现象，写清楚自己的想法和改进建议。'),
      prompt(8, '那次玩得真高兴', '记事', '回想一次开心的活动，把玩的过程和最难忘的瞬间写具体。')
    ];
  }
  if (grade === 3) {
    return [
      prompt(1, '我的植物朋友', '状物', '从颜色、形状、气味等方面写出这种植物的特点。'),
      prompt(2, '看图画，写一写', '记事', '观察图画，写出人物的动作、神情和可能说的话。'),
      prompt(3, '中华传统节日', '记事', '选择一个传统节日，结合自己的经历写一写家里的节日习俗。'),
      prompt(4, '我做了一项小实验', '记事', '写出实验用的材料、步骤和观察到的变化。'),
      prompt(5, '奇妙的想象', '想象', '让熟悉的事物发生一种奇妙的变化，围绕它编一个完整的故事。'),
      prompt(6, '身边那些有特点的人', '写人', '用一件具体的小事，写出身边一个人的鲜明特点。'),
      prompt(7, '国宝大熊猫', '状物', '整理查到的资料，用自己的话介绍大熊猫的外形和生活习性。'),
      prompt(8, '这样想象真有趣', '想象', '假如一种动物失去了原来的特点，它的生活会发生什么变化？')
    ];
  }
  if (grade === 4) {
    return upper ? [
      prompt(1, '推荐一个好地方', '写景', '写清地点和推荐理由，挑一项吸引你的特点具体介绍。'),
      prompt(2, '小小“动物园”', '写人', '家人的哪些特点让你想起某种动物？通过小事写出相似之处。'),
      prompt(3, '写观察日记', '日记', '连续观察一件事物，记录不同时间发现的变化。'),
      prompt(4, '我和____过一天', '想象', '挑一个神话或童话人物，想象一起度过一天时会碰到的奇遇。'),
      prompt(5, '生活万花筒', '记事', '选一件印象深的事，把起因、经过和结果写清楚。'),
      prompt(6, '记一次游戏', '记事', '写一写游戏的规则和过程，抓住最精彩的片段写具体。'),
      prompt(7, '写信', '书信', '给想念的人写封信，用合适的称呼和祝福表达心意。'),
      prompt(8, '我的心儿怦怦跳', '记事', '写一次紧张或激动的经历，留意当时身体和心情的变化。')
    ] : [
      prompt(1, '我的乐园', '写景', '写写你的乐园在哪里、有什么，以及它带给你的快乐。'),
      prompt(2, '我的奇思妙想', '想象', '想象一件小发明，说清它的样子和功能。'),
      prompt(3, '轻叩诗歌大门', '不限', '仿照喜欢的诗歌，试着把眼前的景物或心情写成小诗。'),
      prompt(4, '我的动物朋友', '状物', '设想向朋友介绍一种动物，写清它的外形或习性。'),
      prompt(5, '游____', '写景', '按游览路线写清景物变化，重点刻画最吸引你的地方。'),
      prompt(6, '我学会了____', '记事', '写下学本领的过程，重点说说遇到困难时如何解决。'),
      prompt(7, '我的“自画像”', '写人', '假如班里来了一位新老师，你会用什么事例介绍自己？'),
      prompt(8, '故事新编', '想象', '选一个熟悉的故事，改变一个条件，构思新的经过和结局。')
    ];
  }
  if (grade === 5) {
    return upper ? [
      prompt(1, '我的心爱之物', '状物', '介绍它的样子和来历，写出你格外珍爱它的原因。'),
      prompt(2, '“漫画”老师', '写人', '抓住老师与众不同的特点，选一两件事来写。'),
      prompt(3, '缩写故事', '记事', '保留主要人物、情节和因果关系，用自己的话压缩细节。'),
      prompt(4, '二十年后的家乡', '想象', '想象二十年后回到家乡的见闻，挑几个变化分段写。'),
      prompt(5, '介绍一种事物', '说明文', '分方面介绍事物，试着用列数字、作比较等方法说明特点。'),
      prompt(6, '我想对您说', '书信', '给一位长辈写信，借一件往事表达心里的话。'),
      prompt(7, '____即景', '写景', '观察一处景色，按照时间顺序写下色彩和动静变化。'),
      prompt(8, '推荐一本书', '读后感', '介绍书名和作者，结合一两个片段写清推荐理由。')
    ] : [
      prompt(1, '那一刻，我长大了', '记事', '写一件让你感到自己长大了的事，描写那个瞬间的真实感受。'),
      prompt(2, '写读后感', '读后感', '简要介绍读过的作品，联系生活写出感受最深的一点。'),
      prompt(3, '写一份简单的研究报告', '说明文', '围绕汉字提出一个小问题，根据自己查到的资料写出研究过程和结论。'),
      prompt(4, '他____了', '写人', '用动作、神态和语言写出一个人情绪变化的过程。'),
      prompt(5, '把一个人的特点写具体', '写人', '抓住一两个典型事例，写出人物最突出的特点。'),
      prompt(6, '神奇的探险之旅', '想象', '选好同伴和地点，想象一场险情以及化险为夷的过程。'),
      prompt(7, '中国的世界文化遗产', '说明文', '整理真实资料，分方面介绍一处世界文化遗产。'),
      prompt(8, '漫画的启示', '不限', '简述画面，联系生活写出漫画引发的思考。')
    ];
  }
  if (grade === 6) {
    return upper ? [
      prompt(1, '变形记', '想象', '假如你变成另一种事物，试着用它的视角讲述一段经历。'),
      prompt(2, '多彩的活动', '记事', '既写活动的整体场面，也写印象深刻的人物和细节。'),
      prompt(3, '____让生活更美好', '记事', '选一种爱好或品质，写出它给生活带来的具体改变。'),
      prompt(4, '笔尖流出的故事', '想象', '构思人物和环境，通过情节推动人物的行动和变化。'),
      prompt(5, '围绕中心意思写', '不限', '选一个最有感触的字，从不同角度选择材料，安排好详略。'),
      prompt(6, '学写倡议书', '不限', '说明发出倡议的缘由，列出读者能做到的几项具体行动。'),
      prompt(7, '我的拿手好戏', '记事', '交代拿手本领的来历，把一次展示的过程写具体。'),
      prompt(8, '有你，真好', '写人', '面向你想感谢的人，回忆彼此相处中最打动你的片段。')
    ] : [
      prompt(1, '家乡的风俗', '说明文', '选一种家乡风俗，结合亲历讲清楚它的特点和意义。'),
      prompt(2, '写作品梗概', '不限', '梳理一本书的主要脉络，把重要情节连贯地写出来。'),
      prompt(3, '让真情自然流露', '记事', '回想一件触动自己的事，写清事情经过和心情的变化。'),
      prompt(4, '心愿', '不限', '写出心愿的由来，以及准备怎样实现它。'),
      prompt(5, '插上科学的翅膀飞', '想象', '从一项科学发现出发，想象未来生活里发生的一个故事。'),
      prompt(6, '难忘小学生活', '书信', '选择一位老师或同学，写一封毕业信，回顾共同经历的难忘瞬间。')
    ];
  }
  return [];
}

export function writingTopics(books: Book[], grade: number, upper: boolean): WritingTopic[] {
  const result: WritingTopic[] = [];
  const seen = new Set<string>();
  for (const book of books) {
    if (book.grade !== grade || book.semester !== (upper ? 'up' : 'down') || book.subject !== 'chinese') {
      continue;
    }
    const status = AssetDownloader.shared.stateFor(book.id);
    if (status.active || status.phase === 'failed') {
      continue;
    }
    const outline = DataLoader.tryOutline(book.id);
    outline?.units.forEach((unit: Unit): void => {
      unit.knowledge_points.forEach((point: KnowledgePoint): void => {
        if (!/习作|作文|写话|写作|写日记|看图写|续写故事/.test(point.name)) {
          return;
        }
        const title = point.name.replace(/^习作[：:]/, '').trim();
        if (!title || seen.has(title)) {
          return;
        }
        seen.add(title);
        result.push({
          title: title, guide: point.description.slice(0, 800), genre: '不限',
          source: book.fullName + ' · 第' + unit.unit_number + '单元'
        });
      });
    });
  }
  return result.concat(starterTopics(grade, upper).filter((item: WritingTopic): boolean => !seen.has(item.title)));
}
