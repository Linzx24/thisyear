import 'dart:convert';
import 'dart:io';

import '../analytics/annual_blueprint_models.dart';
import '../analytics/social_analytics_models.dart';
import '../data/chat_repository.dart';
import '../privacy/privacy_anonymizer.dart';

/// 双人专属年度报告 HTML 生成器（单文件离线网页）
///
/// 严格遵循口径：不未经依据推断任何恋爱或情感性质，所有数据均来自确定性本地统计。
class DualReportHtmlGenerator {
  final PrivacyAnonymizer anonymizer;

  DualReportHtmlGenerator({PrivacyAnonymizer? anonymizer})
      : anonymizer = anonymizer ?? PrivacyAnonymizer();

  Future<File> generateForFriend({
    required ChatRepository repository,
    required int year,
    required FriendSocialMetric friend,
    required String outputPath,
    ChatAvatar? peerAvatar,
    List<Map<String, dynamic>> topTopics = const [],
    bool anonymize = false,
  }) async {
    final startTs =
        DateTime(year, 1, 1, 0, 0, 0).millisecondsSinceEpoch ~/ 1000;
    final endTs =
        DateTime(year, 12, 31, 23, 59, 59).millisecondsSinceEpoch ~/ 1000;

    final messages = await repository.getMessages(
      friend.wxid,
      beginTimestamp: startTs,
      endTimestamp: endTs,
      ascending: true,
    );

    final validMsgs =
        messages.where((m) => m.isSend == 0 || m.isSend == 1).toList();
    int firstTs = 0, lastTs = 0, maxSilenceDays = 0;
    int? prevTs;
    final dailyCounts = <String, int>{};
    MessageEvidence? latestNight;
    int latestNightSec = -1;
    final sampleQuotes = <Map<String, dynamic>>[];

    final displayName = anonymize
        ? anonymizer.registerContact(friend.wxid, friend.displayName)
        : friend.displayName;
    final avatarB64 =
        anonymize ? '' : (peerAvatar?.base64Data ?? '');

    for (final m in validMsgs) {
      final ts = m.createTime;
      if (ts <= 0) continue;
      if (firstTs == 0) firstTs = ts;
      lastTs = ts;

      if (prevTs != null) {
        final gapDays = (ts - prevTs) ~/ 86400;
        if (gapDays > maxSilenceDays) maxSilenceDays = gapDays;
      }
      prevTs = ts;

      final dt = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
      final dayKey =
          '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      dailyCounts[dayKey] = (dailyCounts[dayKey] ?? 0) + 1;

      if (m.localType == 1) {
        final clean = m.messageContent.trim();
        if (clean.isNotEmpty && !clean.startsWith('<')) {
          final sec = dt.hour * 3600 + dt.minute * 60 + dt.second;
          if (dt.hour >= 0 && dt.hour < 5 && sec > latestNightSec) {
            latestNightSec = sec;
            latestNight = MessageEvidence(
              sessionWxid: friend.wxid,
              sessionDisplayName: displayName,
              localId: m.localId,
              createTime: ts,
              isFromMe: m.isSend == 1,
              content: anonymize ? anonymizer.sanitizeText(clean) : clean,
            );
          }
          if (clean.length >= 16 &&
              clean.length <= 70 &&
              !clean.contains('http') &&
              sampleQuotes.length < 6) {
            sampleQuotes.add({
              'fromMe': m.isSend == 1,
              'time':
                  '$dayKey ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}',
              'text': anonymize ? anonymizer.sanitizeText(clean) : clean,
            });
          }
        }
      }
    }

    String peakDay = '暂无';
    int peakDayCnt = 0;
    for (final e in dailyCounts.entries) {
      if (e.value > peakDayCnt) {
        peakDayCnt = e.value;
        peakDay = '${e.key}（$peakDayCnt 条）';
      }
    }

    String fmtTs(int ts) {
      if (ts <= 0) return '暂无';
      final dt = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
      return '${dt.year}.${dt.month.toString().padLeft(2, '0')}.${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    }

    final sendPct = friend.totalMessages == 0
        ? 50
        : (friend.sentMessages / friend.totalMessages * 100).round();
    final initPct = (friend.myInitiationRatio * 100).round();

    final payload = jsonEncode({
      'months': friend.monthlyCounts,
      'topics': topTopics,
      'quotes': sampleQuotes,
    });

    final avatarTag = avatarB64.isNotEmpty
        ? '<img class="av" src="data:image/jpeg;base64,$avatarB64" alt="" />'
        : '<span class="av">${displayName.isNotEmpty ? displayName.substring(0, 1) : "?"}</span>';

    final esc = const HtmlEscape();
    final html = '''<!doctype html>
<html lang="zh-CN" data-theme="letter">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1" />
<title>双人年度报告 · 我与 ${esc.convert(displayName)} ($year)</title>
<style>
:root,[data-theme="letter"]{--bg:#faf8f3;--ink:#292a25;--muted:#68675e;--accent:#ae482b;--clay:#d97757;--sage:#527568;--line:#dedbd1;--paper:#f1eee5;--serif:Georgia,STSong,SimSun,serif;--hand:STKaiti,KaiTi,serif}
[data-theme="starlight"]{--bg:#12141a;--ink:#f2efe9;--muted:#9aa0ad;--accent:#e5a95c;--clay:#d89645;--sage:#5c8599;--line:#2a2f3d;--paper:#1a1e28}
[data-theme="minimal"]{--bg:#ffffff;--ink:#141414;--muted:#666666;--accent:#141414;--clay:#404040;--sage:#8c8c8c;--line:#e5e5e5;--paper:#f7f7f7}
*{box-sizing:border-box}
body{margin:0;color:var(--ink);background:var(--bg);font:16px/1.75 "HarmonyOS Sans SC","Microsoft YaHei",sans-serif;font-variant-numeric:tabular-nums}
main,header,footer{width:min(920px,90%);margin:auto}
header,footer{display:flex;align-items:center;justify-content:space-between;padding:20px 0;border-bottom:1px solid var(--line)}
footer{border-bottom:0;border-top:1px solid var(--line);font-size:13px;color:var(--muted)}
section{padding:52px 0;border-bottom:1px solid var(--line)}
.k{font:600 12px/1.6 Arial,sans-serif;letter-spacing:.18em;color:var(--accent)}
h1,h2,.num{font-family:var(--serif);font-weight:normal;margin:0}
h1{font-size:clamp(34px,5vw,56px);margin:14px 0}
h2{font-size:28px;margin:10px 0 18px}
.av{width:64px;height:64px;border-radius:50%;object-fit:cover;display:inline-flex;align-items:center;justify-content:center;background:#e7e2d7;font-size:22px;font-weight:600;color:#292a25}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(180px,1fr));gap:16px;margin-top:24px}
.card{background:var(--paper);border:1px solid var(--line);border-radius:14px;padding:18px}
.card span{display:block;font-size:13px;color:var(--muted)}
.card .num{font-size:28px;margin-top:4px}
.split{height:10px;display:flex;border-radius:10px;overflow:hidden;background:var(--sage);margin:18px 0 8px}
.split i{background:var(--clay)}
.bar{display:flex;align-items:flex-end;height:170px;gap:8px;margin-top:20px}
.bar div{flex:1;height:100%;display:flex;flex-direction:column;justify-content:flex-end;align-items:center;gap:6px;font-size:12px;color:var(--muted)}
.bar i{width:76%;background:var(--clay);border-radius:4px 4px 1px 1px;display:block}
.chips{display:flex;flex-wrap:wrap;gap:10px;margin-top:14px}
.chip{padding:6px 14px;border-radius:999px;background:var(--paper);border:1px solid var(--line);font-size:14px}
.q-list{display:grid;grid-template-columns:1fr 1fr;gap:16px;margin-top:20px}
.q-item{background:var(--paper);border:1px solid var(--line);border-radius:14px;padding:18px}
.q-text{font:20px/1.6 var(--hand);margin:10px 0}
@media(max-width:720px){.q-list{grid-template-columns:1fr}}
</style>
</head>
<body>
<header>
  <strong>$year · 双人专属年度报告</strong>
  <button onclick="window.print()" style="padding:5px 12px;border:1px solid var(--line);border-radius:8px;background:transparent;cursor:pointer;color:inherit">打印 / PDF</button>
</header>
<main>
  <section style="text-align:center">
    <div class="k">DUAL MEMORY · $year</div>
    <div style="margin:18px 0">$avatarTag</div>
    <h1>我与 ${esc.convert(displayName)}</h1>
    <p style="color:var(--muted)">全年有记录的首次对话：${fmtTs(firstTs)}　·　最近一次：${fmtTs(lastTs)}</p>
    <div class="grid">
      <div class="card"><span>全年消息总量</span><div class="num">${friend.totalMessages}</div></div>
      <div class="card"><span>陪伴天数 / 最长连续</span><div class="num">${friend.activeDays} 天 / ${friend.maxStreakDays} 天</div></div>
      <div class="card"><span>最长静默间隔</span><div class="num">$maxSilenceDays 天</div></div>
      <div class="card"><span>最热闹的一天</span><div class="num" style="font-size:18px">$peakDay</div></div>
    </div>
  </section>

  <section>
    <div class="k">01 / 互动比例与节奏</div>
    <h2>你们的十二个月</h2>
    <div class="split"><i style="width:$sendPct%"></i></div>
    <div style="display:flex;justify-content:space-between;font-size:13px;color:var(--muted)">
      <span>我发出 ${friend.sentMessages} 条（$sendPct%）</span>
      <span>我方主动开启对话 $initPct%</span>
      <span>对方发出 ${friend.receivedMessages} 条（${100 - sendPct}%）</span>
    </div>
    <div class="bar" id="mbar"></div>
    <div class="chips" id="topics"></div>
  </section>

  ${latestNight != null ? '''
  <section>
    <div class="k">02 / 最晚的一次深夜对话</div>
    <h2>${fmtTs(latestNight.createTime)}</h2>
    <div class="q-item"><div class="q-text">“${esc.convert(latestNight.content)}”</div><small style="color:var(--muted)">${latestNight.isFromMe ? '我发出' : '对方发出'}</small></div>
  </section>''' : ''}

  <section>
    <div class="k">03 / 留存的对话片段</div>
    <h2>这一年说过的几句话</h2>
    <div class="q-list" id="quotes"></div>
  </section>
</main>
<footer><span>仅反映本地聊天记录统计，不定义真实关系性质</span><span>$year</span></footer>
<script>
const D = $payload;
const maxM = Math.max(1, ...D.months);
document.getElementById('mbar').innerHTML = D.months.map((v,i)=>`<div><i style="height:\${Math.max(4,Math.round(v/maxM*100))}%"></i><span>\${i+1}月</span></div>`).join('');
document.getElementById('topics').innerHTML = (D.topics||[]).map(x=>`<span class="chip">\${x.t} · \${x.c} 次</span>`).join('');
document.getElementById('quotes').innerHTML = (D.quotes||[]).map(q=>`<div class="q-item"><small style="color:var(--muted)">\${q.time} · \${q.fromMe?'我':'对方'}</small><div class="q-text">“\${q.text}”</div></div>`).join('');
</script>
</body>
</html>''';

    final file = File(outputPath);
    await file.parent.create(recursive: true);
    return file.writeAsString(html);
  }
}
