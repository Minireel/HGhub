// Run with python tests/plugin_manager_ui.py; the driver starts an isolated fake stdio broker.
import {expect,open,test} from "nsh/test";

test("batch enable and disable mixed states, confirm deletion and report per-source failure",async()=>{
  const app=await open("./App.tsx",{width:1180,height:800,platform:"windows"});
  await app.press("插件");
  await app.waitFor("甲片源");
  expect(app.texts()).not.toContain("纳入推荐");
  await app.press("label:乙片源");
  await app.press("label:启用或停用 乙片源");
  await app.waitFor("已停用");
  await app.press("批量管理");
  await app.press("全选当前");
  expect(app.texts()).toContain("已选 4 个");
  await app.press("批量启用 (2)");
  await app.waitFor("批量启用：1 个成功，1 个失败，2 个无需操作或已变化");
  expect(app.texts()).toContain("丙片源：模拟初始化失败");
  await app.press("清除选择");
  await app.press("label:选择 解析器");
  await app.press("label:选择 丙片源");
  await app.press("批量停用 (2)");
  await app.waitFor("批量停用：2 个成功");
  await app.press("label:选择 解析器");
  await app.press("label:选择 丙片源");
  await app.press("批量卸载 (2)");
  expect(app.texts()).toContain("卸载 2 个插件？");
  await app.press("取消");
  expect(app.texts()).toContain("解析器");
  await app.press("批量卸载 (2)");
  await app.press("确认批量卸载");
  await app.waitFor("批量卸载：1 个成功，1 个失败");
  expect(app.texts()).toContain("丙片源：模拟删除失败");
  expect(app.texts()).not.toContain("解析器");
  expect(app.texts()).toContain("已选 1 个");
});

test("recommendation source settings saves single or tag choices and cancel leaves state intact",async()=>{
  const app=await open("./App.tsx",{width:1180,height:800,platform:"windows"});
  await app.press("设置");
  await app.press("插件与内容");
  await app.waitFor("推荐片源");
  // Legacy exclusion of 乙 is retained; the first explicit save switches
  // from an implicit exclusion to a persisted scope, without a migration write.
  await app.waitFor("已选 1 个片源");
  await app.press("选择片源");
  expect(app.texts()).toContain("按标签快速选源");
  expect(app.texts()).not.toContain("解析器");
  await app.press("单选");
  await app.press("label:推荐片源： 乙片源");
  await app.press("取消");
  expect(app.texts()).toContain("已选 1 个片源");
  await app.press("选择片源");
  await app.press("单选");
  await app.press("label:推荐片源： 乙片源");
  await app.press("保存选择");
  await app.waitFor("已保存推荐片源");
  await app.press("选择片源");
  await app.press("# 蓝色");
  await app.press("保存选择");
  await app.waitFor("已选 2 个片源");
});
