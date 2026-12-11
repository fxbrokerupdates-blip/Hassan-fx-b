import {test} from 'node:test';
import assert from 'node:assert/strict';
import {nbsCpiLinks,parseNbsCpi,linkNbsPrevious} from './nbs-cpi.mjs';
const nov={reference:'2026-11',url:'https://www.stats.gov.cn/sj/zxfb/202612/t20261209_1966050.html'};
const oct={reference:'2026-10',url:'https://www.stats.gov.cn/sj/zxfb/202611/t20261109_1965795.html'};
const now=new Date('2026-12-11T11:00:00Z');
const page=(month,date,annual,monthly)=>'<h1>2026年'+month+'月份居民消费价格同比上涨'+annual+'%</h1><time>'+date+' 09:30</time><p>2026年'+month+'月份，全国居民消费价格同比上涨'+annual+'%。其中，城市上涨0.7%。</p><p>'+month+'月份，全国居民消费价格环比'+monthly+'。</p>';
test('exact headline and monthly data, previous period linked independently',()=>{
 const rows=linkNbsPrevious([...parseNbsCpi(page(11,'2026/12/09','0.6','下降0.2%'),nov,now),...parseNbsCpi(page(10,'2026/11/09','0.7','持平'),oct,now)]);
 assert.deepEqual(rows.map(x=>x.actual.value),['0.6%','-0.2%','0.7%','0.0%']);
 assert.deepEqual(rows.slice(0,2).map(x=>x.previous.value),['0.7%','0.0%']);
 assert.equal(rows[0].utc,'2026-12-09T01:30:00Z');assert.equal(rows[0].forecast,undefined);
});
test('bounded original publication discovery, ignore external and commentary pages',()=>{
 const html='<a href="./202612/t20261209_1966050.html">2026年11月份居民消费价格同比上涨0.6%</a><a href="./202611/t20261109_1965795.html">2026年10月份居民消费价格同比上涨0.7%</a><a href="https://example.com/sj/zxfb/202612/t20261209_1966050.html">2026年11月份居民消费价格同比上涨0.6%</a>';
 assert.deepEqual(nbsCpiLinks(html),[nov,oct]);
});
test('reject incorrect reference, timestamp and explicitly restricted content',()=>{
 const html=page(11,'2026/12/09','0.6','下降0.2%');
 assert.throws(()=>parseNbsCpi(html,oct,now));assert.throws(()=>parseNbsCpi(html.replace('09:30','10:00'),nov,now));assert.throws(()=>parseNbsCpi(html+'不得转载',nov,now));
});
