'use strict';
// Curated Edge neural voices: male, female and dialect options.
const VOICES = [
  { id: 'zh-CN-XiaoxiaoNeural', name: '晓晓', group: '女声', style: '温柔自然', tags: ['女声', '温柔', '自然', '默认', '女生', '女'] },
  { id: 'zh-CN-XiaoyiNeural', name: '晓伊', group: '女声', style: '灵动甜亮', tags: ['女声', '活泼', '甜', '灵动', '女生', '女'] },
  { id: 'zh-CN-YunxiNeural', name: '云希', group: '男声', style: '清朗少年', tags: ['男声', '年轻', '清朗', '少年', '男生', '男', '默认男声'] },
  { id: 'zh-CN-YunyangNeural', name: '云扬', group: '男声', style: '沉稳播音', tags: ['男声', '沉稳', '播音', '新闻', '大气', '男生', '男'] },
  { id: 'zh-CN-YunjianNeural', name: '云健', group: '男声', style: '浑厚有力', tags: ['男声', '浑厚', '有力', '磁性', '成熟', '男生', '男'] },
  { id: 'zh-CN-YunxiaNeural', name: '云夏', group: '男声', style: '清爽少年', tags: ['男声', '少年', '清爽', '少年感', '男生', '男'] },
  { id: 'zh-CN-liaoning-XiaobeiNeural', name: '晓北', group: '方言', style: '东北话', tags: ['方言', '东北', '东北话', '辽宁', '女声'] },
  { id: 'zh-CN-shaanxi-XiaoniNeural', name: '晓妮', group: '方言', style: '陕西话', tags: ['方言', '陕西', '陕西话', '中原官话', '女声'] },
  { id: 'zh-HK-HiuMaanNeural', name: '曉曼', group: '方言', style: '粤语女声', tags: ['方言', '粤语', '广东话', '白话', '香港', '女声'] },
  { id: 'zh-HK-WanLungNeural', name: '雲龍', group: '方言', style: '粤语男声', tags: ['方言', '粤语', '广东话', '白话', '香港', '男声'] },
  { id: 'zh-HK-HiuGaaiNeural', name: '曉佳', group: '方言', style: '粤语女声', tags: ['方言', '粤语', '广东话', '香港', '女声'] },
  { id: 'zh-TW-HsiaoChenNeural', name: '曉臻', group: '方言', style: '台湾女声', tags: ['方言', '台湾', '台湾腔', '国语', '女声'] },
  { id: 'zh-TW-YunJheNeural', name: '雲哲', group: '方言', style: '台湾男声', tags: ['方言', '台湾', '台湾腔', '国语', '男声'] },
  { id: 'zh-TW-HsiaoYuNeural', name: '曉雨', group: '方言', style: '台湾女声', tags: ['方言', '台湾', '台湾腔', '女声'] }
];
const DEFAULT_VOICE = 'zh-CN-XiaoxiaoNeural';
const ALIASES = {
  '女声': 'zh-CN-XiaoxiaoNeural', '女生': 'zh-CN-XiaoxiaoNeural', '女': 'zh-CN-XiaoxiaoNeural', '温柔': 'zh-CN-XiaoxiaoNeural', '自然': 'zh-CN-XiaoxiaoNeural',
  '活泼': 'zh-CN-XiaoyiNeural', '甜': 'zh-CN-XiaoyiNeural', '灵动': 'zh-CN-XiaoyiNeural',
  '男声': 'zh-CN-YunxiNeural', '男生': 'zh-CN-YunxiNeural', '男': 'zh-CN-YunxiNeural', '年轻': 'zh-CN-YunxiNeural', '清朗': 'zh-CN-YunxiNeural', '少年': 'zh-CN-YunxiNeural',
  '沉稳': 'zh-CN-YunyangNeural', '播音': 'zh-CN-YunyangNeural', '新闻': 'zh-CN-YunyangNeural', '大气': 'zh-CN-YunyangNeural',
  '浑厚': 'zh-CN-YunjianNeural', '磁性': 'zh-CN-YunjianNeural', '成熟': 'zh-CN-YunjianNeural', '有力': 'zh-CN-YunjianNeural',
  '清爽': 'zh-CN-YunxiaNeural', '少年感': 'zh-CN-YunxiaNeural',
  '方言': 'zh-CN-liaoning-XiaobeiNeural', '东北': 'zh-CN-liaoning-XiaobeiNeural', '东北话': 'zh-CN-liaoning-XiaobeiNeural', '辽宁': 'zh-CN-liaoning-XiaobeiNeural',
  '陕西': 'zh-CN-shaanxi-XiaoniNeural', '陕西话': 'zh-CN-shaanxi-XiaoniNeural',
  '粤语': 'zh-HK-HiuMaanNeural', '广东话': 'zh-HK-HiuMaanNeural', '白话': 'zh-HK-HiuMaanNeural',
  '粤语男声': 'zh-HK-WanLungNeural', '粤语女声': 'zh-HK-HiuMaanNeural', '台湾': 'zh-TW-HsiaoChenNeural', '台湾腔': 'zh-TW-HsiaoChenNeural', '台湾女声': 'zh-TW-HsiaoChenNeural', '台湾男声': 'zh-TW-YunJheNeural'
};
function resolveVoice(input) {
  const raw = String(input || '').trim(); if (!raw) return null;
  const low = raw.toLowerCase();
  let v = VOICES.find(x => x.id.toLowerCase() === low); if (v) return v;
  v = VOICES.find(x => x.name === raw || raw.includes(x.name)); if (v) return v;
  v = VOICES.find(x => x.style === raw || x.id.toLowerCase().includes(low)); if (v) return v;
  if (ALIASES[raw]) { v = VOICES.find(x => x.id === ALIASES[raw]); if (v) return v; }
  for (const x of VOICES) { if (x.tags.some(t => raw === t || raw.includes(t))) return x; }
  return null;
}
module.exports = { VOICES, DEFAULT_VOICE, resolveVoice };
