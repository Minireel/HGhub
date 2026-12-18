import { expect, open, test } from "nsh/test";

test("fast history reversal retains the latest page and search input", async () => {
  const app=await open("../App.tsx",{platform:"windows",width:1060,height:700,colorScheme:"dark",clock:{}});
  app.clock?.pause();
  await app.press("分类");
  await app.press("label:打开搜索页面");
  await app.press("label:上一页");
  await app.press("label:下一页");
  await app.clock?.runFor(250);
  expect(app.count("id:page-motion-search")).toBe(1);
  expect(app.shows("id:page-motion-category")).toBe(false);
  await app.type("label:搜索关键词","motion 草稿");
  expect(app.value("label:搜索关键词")).toBe("motion 草稿");
});

test("drawer can reverse its exit without unmounting the current stage", async () => {
  const app=await open("./PlayerHarness.tsx",{platform:"windows",width:1380,height:860,colorScheme:"dark",clock:{}});
  const panel="id:player-drawer-panel";
  await app.waitFor(panel);
  app.clock?.pause();
  await app.press("label:收起侧栏");
  await app.clock?.runFor(52);
  await app.press("选集");
  await app.clock?.runFor(280);
  expect(app.count(panel)).toBe(1);
  expect(app.texts()).toContain("锁定");
  expect(app.texts()).toContain("测试样片");
  await app.press("label:收起侧栏");
  await app.clock?.runFor(250);
  expect(app.shows(panel)).toBe(false);
  expect(app.texts()).not.toContain("锁定");
});

test("system reduced motion lands immediately and leaves no stale drawer",async()=>{
  const app=await open("./PlayerHarness.tsx",{platform:"windows",width:1380,height:860,colorScheme:"dark",reducedMotion:true,clock:{}});
  expect(app.shows("id:player-drawer-panel")).toBe(true);
  app.clock?.pause();
  await app.press("label:收起侧栏");
  expect(app.shows("id:player-drawer-panel")).toBe(false);
  await app.press("选集");
  expect(app.count("id:player-drawer-panel")).toBe(1);
  expect(app.texts()).toContain("锁定");
});

test("native animation graph has intermediate and settled frames; reduced motion skips them",async()=>{
  const read=async(app:Awaited<ReturnType<typeof open>>) => {
    await app.press("取帧");
    await app.clock?.runFor(17);
    const sample=app.texts().find(s=>/^\d+\.\d+,-?\d+\.\d+$/.test(s));
    if (!sample) throw Error("native graph did not return a sample");
    return sample.split(",").map(Number);
  };
  const normal=await open("./MotionFrames.fixture.tsx",{platform:"windows",clock:{}});
  normal.clock?.pause();
  await normal.press("前进");
  await normal.clock?.runFor(34);
  const [alpha,x]=await read(normal);
  expect(alpha).toBeGreaterThan(0.48);
  expect(alpha).toBeLessThan(1);
  expect(x).toBeGreaterThan(0);
  expect(x).toBeLessThan(10);
  await normal.press("后退");
  await normal.clock?.runFor(34);
  const [backAlpha,backX]=await read(normal);
  expect(backAlpha).toBeLessThan(1);
  expect(backX).toBeLessThan(0);
  await normal.clock?.runFor(200);
  const end=await read(normal);
  expect(end).toEqual([1,0]);
  const reduced=await open("./MotionFrames.fixture.tsx",{platform:"windows",clock:{},reducedMotion:true});
  reduced.clock?.pause();
  await reduced.press("前进");
  const reducedEnd=await read(reduced);
  expect(reducedEnd).toEqual([1,0]);
  console.log(JSON.stringify({forward:[alpha,x],back:[backAlpha,backX],end,reducedEnd}));
});
