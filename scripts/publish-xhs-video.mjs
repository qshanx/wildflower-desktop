import { createHash } from 'node:crypto';
import { createReadStream } from 'node:fs';
import { copyFile, lstat, mkdir, mkdtemp, readFile, readdir, rename, rm, writeFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import { basename, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { chromium } from 'playwright';

const root = fileURLToPath(new URL('../', import.meta.url));
const queue = join(root, 'artifacts', '小红书视频发布', '待发布');
const local = join(root, '.local', 'xhs-video-publisher');
const records = join(local, 'records');
const creator = 'https://creator.xiaohongshu.com';
const normalize = text => text.replace(/\s+/gu, ' ').trim();

async function hashVideo(file) {
  const hash = createHash('sha256');
  for await (const chunk of createReadStream(file)) hash.update(chunk);
  return hash.digest('hex');
}

async function readJob(name) {
  const folder = join(queue, name);
  const files = await readdir(folder, { withFileTypes: true });
  const draft = files.find(file => file.name === '发布文案.md');
  if (!draft) return;
  const videos = files.filter(file => file.isFile() && /\.mp4$/i.test(file.name));
  if (!draft.isFile() || videos.length !== 1) throw Error('需要一条 MP4 成片和一份普通文案文件');
  const caption = (await readFile(join(folder, draft.name), 'utf8')).replace(/\r\n/g, '\n').trim();
  const match = /^# ([^\n]+)\n+([\s\S]+)$/.exec(caption);
  if (!match || !match[1].trim() || !match[2].trim()) throw Error('文案需要一级标题和正文');
  const video = join(folder, videos[0].name);
  if (!(await lstat(video)).size) throw Error('视频为空');
  const digest = await hashVideo(video);
  const record = await readFile(join(records, digest + '.json'), 'utf8').catch(error => {
    if (error.code !== 'ENOENT') throw error;
  });
  const previous = record === undefined ? undefined : JSON.parse(record);
  if (record !== undefined && !['已提交', '待核对'].includes(previous?.state)) throw Error('发布记录无效');
  return { video, digest, title: match[1].trim(), body: match[2].trim(), previous };
}

async function readJobs() {
  const jobs = [];
  const invalid = [];
  const dirs = await readdir(queue, { withFileTypes: true });
  for (const dir of dirs.sort((a, b) => a.name.localeCompare(b.name))) {
    if (!dir.isDirectory() || dir.name.startsWith('.')) continue;
    try {
      const job = await readJob(dir.name);
      if (job) jobs.push(job);
    } catch (error) {
      invalid.push({ folder: dir.name, reason: error.message });
    }
  }
  return { jobs, invalid };
}

async function one(locator, label) {
  const visible = locator.filter({ visible: true });
  await visible.first().waitFor({ state: 'visible', timeout: 12000 });
  if (await visible.count() !== 1) throw Error(`无法唯一定位${label}`);
  return visible;
}

async function withCreator(action) {
  const config = JSON.parse(await readFile(join(local, 'account.json'), 'utf8'));
  if (!/^[a-f0-9]{24}$/.test(config.profileId) || !/^\d+$/.test(config.publicId)) throw Error('发布账号配置有误');
  const { createDedicatedXhsBrowser } = await import(pathToFileURL(join(homedir(), '.codex', 'skills',
    'xhs-private-message-tool', 'scripts', 'xhs_dedicated_browser.mjs')));
  let context;
  const browser = createDedicatedXhsBrowser({
    accountId: config.profileId,
    launch: async (profile, options) => (context = await chromium.launchPersistentContext(profile, options))
  });
  await browser.start();
  try {
    await browser.selfTest();
    await browser.login();
    const identity = await browser.readEnrollmentIdentity();
    if (!identity?.nickname || identity.publicId !== config.publicId) throw Error('当前浏览器身份不符或需要重新登录');
    const page = await context.newPage();
    await page.goto(creator, { waitUntil: 'domcontentloaded', timeout: 25000 });
    await one(page.getByText(new RegExp(`^小红书账号[：:]\\s*${config.publicId}$`)), '创作中心账号号');
    const editorAccount = async () => {
      if (new URL(page.url()).origin !== creator || await page.getByText(identity.nickname, { exact: true }).filter({ visible: true }).count() === 0) {
        throw Error('创作中心的登录身份已变化');
      }
    };
    await action(page, editorAccount);
  } finally {
    await browser.stop();
  }
}

async function readReviewStatus(page, title) {
  await page.goto(creator + '/new/note-manager', { waitUntil: 'domcontentloaded', timeout: 12000 });
  const note = await one(page.getByText(title, { exact: true }), '刚发布的笔记');
  return note.evaluate(element => {
    for (let row = element.parentElement; row; row = row.parentElement) {
      const text = row.innerText;
      const entries = text.match(/\d{4}-\d{2}-\d{2} \d{2}:\d{2}/g);
      if (entries?.length === 1) {
        if (text.includes('审核中')) return '审核中';
        if (text.includes('未通过')) return '未通过';
        return '已在笔记管理列出';
      }
      if (entries?.length > 1) break;
    }
    return '笔记已列出，审核状态待回读';
  });
}

async function publish(job) {
  const working = await mkdtemp(join(local, 'upload-'));
  try {
    const stagedVideo = join(working, basename(job.video));
    await copyFile(job.video, stagedVideo);
    if (await hashVideo(stagedVideo) !== job.digest) throw Error('成片在准备期间发生变化');
    await withCreator(async (page, verifyAccount) => {
      await (await one(page.getByText('发布笔记', { exact: true }), '发布笔记入口')).click();
      await page.waitForURL(url => url.pathname === '/publish/publish', { timeout: 12000 });
      await verifyAccount();
      await page.getByText('拖拽视频到此或点击上传', { exact: true }).waitFor();
      const input = page.locator('input[type="file"][accept*=".mp4"]');
      if (await input.count() !== 1) throw Error('视频上传入口不一致');
      await input.setInputFiles(stagedVideo);
      await page.getByText(basename(stagedVideo), { exact: true }).first().waitFor({ timeout: 90000 });

      const title = await one(page.getByPlaceholder('填写标题会有更多赞哦'), '标题');
      const body = await one(page.locator('[contenteditable="true"][role="textbox"]'), '正文');
      if ((await title.inputValue()).trim() || (await body.innerText()).trim()) throw Error('编辑器已有内容');
      await title.fill(job.title);
      await body.fill(job.body);
      await title.click();
      if (await title.inputValue() !== job.title || normalize(await body.innerText()) !== normalize(job.body)) {
        throw Error('标题或正文回读不一致');
      }
      await verifyAccount();
      await page.getByText('公开可见', { exact: true }).first().waitFor();
      const submit = await one(page.getByText('发布', { exact: true }), '最终发布按钮');
      await submit.click({ trial: true, timeout: 30000 });

      const receipt = join(records, job.digest + '.json');
      const details = { title: job.title, submittedAt: new Date().toISOString() };
      await writeFile(receipt, JSON.stringify({ ...details, state: '待核对' }), { flag: 'wx', mode: 0o600 });
      await submit.click({ timeout: 10000 });
      await page.getByText('发布成功', { exact: true }).waitFor({ timeout: 25000 });
      const confirmed = join(working, 'receipt.json');
      await writeFile(confirmed, JSON.stringify({ ...details, state: '已提交', confirmedAt: new Date().toISOString() }), { mode: 0o600 });
      await rename(confirmed, receipt);
      const review = await readReviewStatus(page, job.title).catch(() => '审核状态待回读');
      console.log(JSON.stringify({ status: '已提交', title: job.title, account: '已核验', receipt: '创作中心显示发布成功', review }));
    });
  } finally {
    await rm(working, { recursive: true, force: true });
  }
}

const mode = process.argv[2] || '--check';
try {
  if (mode === '--verify-session') {
    await withCreator(async (_page, verifyAccount) => {
      await verifyAccount();
      console.log(JSON.stringify({ status: '账号已核验', creator: '小红书官方创作中心' }));
    });
  } else {
    if (!['--check', '--publish-next'].includes(mode)) throw Error('未知运行模式');
    const { jobs, invalid } = await readJobs();
    if (invalid.length) console.log(JSON.stringify({ status: '部分队列项目无效', invalid }));
    const ambiguous = jobs.filter(job => job.previous?.state === '待核对');
    const ready = [];
    const queued = new Set();
    for (const job of jobs) {
      if (job.previous || queued.has(job.digest)) continue;
      queued.add(job.digest);
      ready.push(job);
    }
    if (ambiguous.length) console.log(JSON.stringify({ status: '提交待核对', titles: ambiguous.map(job => job.title) }));
    if (mode === '--publish-next' && ready.length) {
      await publish(ready[0]);
    } else {
      console.log(JSON.stringify({ status: ready.length ? '有待发布视频' : '无新视频', ready: ready.map(job => job.title), skipped: jobs.length - ready.length }));
    }
  }
} catch (error) {
  console.error(JSON.stringify({ status: '发布受阻', reason: error.message.split('\n')[0] }));
  process.exitCode = 1;
}
