use super::*;
use std::collections::BTreeSet;

#[derive(Clone, Default, Deserialize, Serialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct PluginGroups {
    pub groups: Vec<PluginGroup>,
    pub selected_id: Option<String>,
}

#[derive(Clone, Deserialize, Serialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct PluginGroup {
    pub id: String,
    pub name: String,
    pub plugin_ids: Vec<String>,
}

impl PluginGroups {
    fn validate(&self) -> Result<()> {
        let mut ids = BTreeSet::new();
        for group in &self.groups {
            if group.id.trim().is_empty() || !ids.insert(&group.id) {
                return Err(PluginError::invalid("插件组 ID 不能为空或重复"));
            }
            if group.name.trim().is_empty() {
                return Err(PluginError::invalid("插件组名称不能为空"));
            }
            let mut plugins = BTreeSet::new();
            if group
                .plugin_ids
                .iter()
                .any(|id| id.is_empty() || !plugins.insert(id))
            {
                return Err(PluginError::invalid("组内插件 ID 不能为空或重复"));
            }
        }
        if self
            .selected_id
            .as_ref()
            .is_some_and(|id| !ids.contains(id))
        {
            return Err(PluginError::invalid("选中的插件组不存在"));
        }
        Ok(())
    }

    pub(super) fn contains(&self, id: &str) -> bool {
        self.selected_id.as_ref().is_none_or(|selected| {
            self.groups.iter().any(|group| {
                &group.id == selected && group.plugin_ids.iter().any(|plugin| plugin == id)
            })
        })
    }

    pub(super) fn open(path: &std::path::Path) -> Result<Self> {
        if !path.exists() {
            return Ok(Self::default());
        }
        let data: Self = serde_json::from_slice(&std::fs::read(path)?)
            .map_err(|_| PluginError::internal("插件组文件损坏，原文件已保留"))?;
        data.validate()?;
        Ok(data)
    }
}

impl PluginManager {
    pub fn groups(&self) -> PluginGroups {
        self.groups.lock().unwrap().clone()
    }

    pub async fn set_groups(&self, next: PluginGroups) -> Result<PluginGroups> {
        next.validate()?;
        let _playback = self.playback_gate.write().await;
        let _mutation = self.mutation.lock().await;
        let plugins = self
            .plugins
            .read()
            .await
            .values()
            .cloned()
            .collect::<Vec<_>>();
        let mut guards = Vec::with_capacity(plugins.len());
        for plugin in &plugins {
            guards.push(plugin.lock().await);
        }
        // Persist first. A failed save leaves the active group and workers untouched.
        atomic_write(
            &self.root.join("groups.json"),
            &serde_json::to_vec_pretty(&next)
                .map_err(|_| PluginError::internal("无法保存插件组"))?,
        )?;
        for mut p in guards {
            let in_group = next.contains(&p.entry.meta.id);
            if p.in_group == in_group {
                continue;
            }
            p.in_group = in_group;
            p.revision = uuid::Uuid::new_v4().to_string();
            if !in_group {
                Self::stop_active_worker(&mut p);
                self.sessions.release_plugin(&p.entry.meta.id);
            }
        }
        *self.groups.lock().unwrap() = next.clone();
        Ok(next)
    }
}
