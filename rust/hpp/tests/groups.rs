use hghub_hpp::{ipc, manager::PluginGroups, PluginManager};
use serde_json::{json, Value};
use std::{sync::Arc, time::Duration};

fn source(id: &str) -> String {
    format!(
        r#"
export const meta={{id:"{id}",name:"{id}",version:"1.0.0",protocol:1,
settings:[{{key:"label",type:"text",label:"Label",default:"default"}}]}};
export default hg=>({{
 media:{{getDetail({{id}}){{return {{id,title:hg.settings.get('label'),playlists:[{{id:'main',episodes:[]}}]}};}},
 resolvePlayback(){{return {{streams:[{{url:'https://fixture.invalid/movie.mp4',format:'progressive'}}]}};}}}},
 search:{{async search({{query}}){{
   if(query==='login'){{
     await hg.storage.set('token','logged-in');
     await hg.cookies.set({{url:'https://fixture.invalid',cookie:{{name:'session',value:'retained'}}}});
   }}
   return {{items:[{{id:'one',title:hg.settings.get('label')+'|'+(await hg.storage.get('token'))+'|'+JSON.stringify(await hg.cookies.get({{url:'https://fixture.invalid'}}))}}]}};
 }}}}
}});
"#
    )
}

fn groups(selected: Option<&str>, a: &[&str], b: &[&str]) -> PluginGroups {
    serde_json::from_value(json!({
        "groups":[
            {"id":"learn","name":"学习","pluginIds":a},
            {"id":"fun","name":"娱乐","pluginIds":b}
        ],"selectedId":selected
    }))
    .unwrap()
}

async fn search(m: &PluginManager, id: &str, query: &str) -> hghub_hpp::Result<Value> {
    m.call(
        id,
        "search.search",
        json!({"query":query}),
        uuid::Uuid::new_v4().to_string(),
    )
    .await
}

#[tokio::test]
async fn switching_groups_preserves_settings_login_and_manual_disable() {
    let dir = tempfile::tempdir().unwrap();
    let m = PluginManager::open(dir.path().into()).unwrap();
    for id in ["fixture.a", "fixture.b", "fixture.shared", "fixture.off"] {
        assert_eq!(
            m.import_code(source(id), None, false).await.unwrap().status,
            "ready"
        );
    }
    m.settings_set("fixture.a", "label".into(), json!("custom"))
        .await
        .unwrap();
    search(&m, "fixture.a", "login").await.unwrap();
    m.set_enabled("fixture.off", false).await.unwrap();
    let a = ["fixture.a", "fixture.shared", "fixture.off"];
    let b = ["fixture.b", "fixture.shared", "fixture.off"];
    m.set_groups(groups(Some("learn"), &a, &b)).await.unwrap();
    let shared = m
        .list()
        .await
        .into_iter()
        .find(|p| p.meta.id == "fixture.shared")
        .unwrap()
        .revision;
    assert_eq!(
        search(&m, "fixture.b", "x").await.unwrap_err().code,
        "UNSUPPORTED"
    );
    m.set_groups(groups(Some("fun"), &a, &b)).await.unwrap();
    assert_eq!(
        search(&m, "fixture.a", "x").await.unwrap_err().code,
        "UNSUPPORTED"
    );
    let info = m
        .settings_set("fixture.a", "label".into(), json!("updated"))
        .await
        .unwrap();
    assert_eq!(info.status, "outOfGroup");
    assert!(info.error.is_none());
    let info = m.set_enabled("fixture.a", true).await.unwrap();
    assert!(info.enabled && !info.in_group && info.error.is_none());
    m.set_groups(groups(Some("learn"), &a, &b)).await.unwrap();
    let result = search(&m, "fixture.a", "read").await.unwrap();
    let title = result["items"][0]["title"].as_str().unwrap();
    assert!(title.starts_with("updated|logged-in|"), "{title}");
    assert!(title.contains("retained"), "{title}");
    let all = m.list().await;
    assert_eq!(
        all.iter()
            .find(|p| p.meta.id == "fixture.off")
            .unwrap()
            .status,
        "disabled"
    );
    assert_eq!(
        all.iter()
            .find(|p| p.meta.id == "fixture.shared")
            .unwrap()
            .revision,
        shared
    );
    drop(m);
    let m = PluginManager::open(dir.path().into()).unwrap();
    assert_eq!(m.groups().selected_id.as_deref(), Some("learn"));
    assert_eq!(
        search(&m, "fixture.b", "x").await.unwrap_err().code,
        "UNSUPPORTED"
    );
    assert!(
        search(&m, "fixture.a", "read").await.unwrap()["items"][0]["title"]
            .as_str()
            .unwrap()
            .contains("logged-in")
    );
    m.set_groups(groups(None, &a, &b)).await.unwrap();
    assert!(search(&m, "fixture.b", "read").await.is_ok());
    assert_eq!(
        search(&m, "fixture.off", "read").await.unwrap_err().code,
        "UNSUPPORTED"
    );
}

#[tokio::test]
async fn empty_group_blocks_new_import_factory_discovery_and_host_restart() {
    let dir = tempfile::tempdir().unwrap();
    let m = PluginManager::open(dir.path().into()).unwrap();
    m.set_groups(groups(Some("learn"), &[], &[])).await.unwrap();
    let code = "export const meta={id:'fixture.later',name:'Later',version:'1.0.0',protocol:1};export default hg=>{throw new Error('factory executed');};";
    let info = m.import_code(code.into(), None, false).await.unwrap();
    assert_eq!(info.status, "outOfGroup");
    assert!(info.error.is_none());
    assert!(m.list().await[0].error.is_none());
    m.initialize_enabled().await;
    assert!(m.list().await[0].error.is_none());
    assert_eq!(
        m.retry("fixture.later").await.err().unwrap().code,
        "UNSUPPORTED"
    );
    drop(m);
    let m = PluginManager::open(dir.path().into()).unwrap();
    assert_eq!(m.list().await[0].status, "outOfGroup");
    assert!(m.list().await[0].error.is_none());
    assert_eq!(
        m.set_groups(groups(None, &[], &[]))
            .await
            .unwrap()
            .selected_id,
        None
    );
    assert_eq!(m.list().await[0].status, "failed");
}

#[tokio::test]
async fn invalid_or_failed_group_save_leaves_current_workers_untouched() {
    let dir = tempfile::tempdir().unwrap();
    let m = Arc::new(PluginManager::open(dir.path().into()).unwrap());
    m.import_code(source("fixture.a"), None, false)
        .await
        .unwrap();
    let current = groups(Some("learn"), &["fixture.a"], &[]);
    m.set_groups(current.clone()).await.unwrap();
    let revision = m.list().await[0].revision.clone();
    for invalid in [
        json!({"groups":[],"selectedId":"missing"}),
        json!({"groups":[{"id":"a","name":" ","pluginIds":[]}],"selectedId":null}),
        json!({"groups":[{"id":"a","name":"A","pluginIds":["x","x"]}],"selectedId":null}),
        json!({"groups":[{"id":"a","name":"A","pluginIds":[]},{"id":"a","name":"B","pluginIds":[]}],"selectedId":null}),
    ] {
        assert_eq!(
            ipc::dispatch(&m, "groups.set".into(), invalid)
                .await
                .unwrap_err()
                .code,
            "INVALID_ARGUMENT"
        );
    }
    std::fs::remove_file(dir.path().join("groups.json")).unwrap();
    std::fs::create_dir(dir.path().join("groups.json")).unwrap();
    assert!(m
        .set_groups(groups(Some("fun"), &["fixture.a"], &[]))
        .await
        .is_err());
    assert_eq!(
        serde_json::to_value(m.groups()).unwrap(),
        serde_json::to_value(current).unwrap()
    );
    assert_eq!(m.list().await[0].revision, revision);
    assert_eq!(m.list().await[0].status, "ready");
    assert!(search(&m, "fixture.a", "read").await.is_ok());
}

#[tokio::test]
async fn switching_cancels_inflight_search_and_slow_media_prepare() {
    let started = Arc::new(tokio::sync::Semaphore::new(0));
    let signal = started.clone();
    let app = axum::Router::new().route(
        "/slow",
        axum::routing::get(move || {
            let signal = signal.clone();
            async move {
                signal.add_permits(1);
                tokio::time::sleep(Duration::from_secs(20)).await;
                "done"
            }
        }),
    );
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let url = format!("http://{}/slow", listener.local_addr().unwrap());
    let server = tokio::spawn(async move {
        axum::serve(listener, app).await.unwrap();
    });
    let dir = tempfile::tempdir().unwrap();
    let m = Arc::new(PluginManager::with_mode(dir.path().into(), Some(false)).unwrap());
    let code = source("fixture.slow")
        .replace("resolvePlayback(){return", &format!("async resolvePlayback(){{await hg.http.fetch({{url:'{url}',credentials:'omit',cache:{{ttlSec:0}}}});return"))
        .replace("async search({query}){", &format!("async search({{query}}){{await hg.http.fetch({{url:'{url}?search',credentials:'omit',cache:{{ttlSec:0}}}});"));
    m.import_code(code, None, false).await.unwrap();
    let searcher = m.clone();
    let search_task = tokio::spawn(async move { search(&searcher, "fixture.slow", "x").await });
    let player = m.clone();
    let media_task = tokio::spawn(async move {
        player
            .prepare_media(
                "fixture.slow",
                json!({"mediaId":"one","episodeId":"ep","reason":"play"}),
                0,
                None,
                "prepare".into(),
            )
            .await
    });
    tokio::time::timeout(Duration::from_secs(5), started.acquire_many(2))
        .await
        .unwrap()
        .unwrap()
        .forget();
    tokio::time::timeout(
        Duration::from_secs(3),
        m.set_groups(groups(Some("learn"), &[], &[])),
    )
    .await
    .unwrap()
    .unwrap();
    assert_eq!(
        tokio::time::timeout(Duration::from_secs(3), search_task)
            .await
            .unwrap()
            .unwrap()
            .unwrap_err()
            .code,
        "CANCELLED"
    );
    assert_eq!(
        tokio::time::timeout(Duration::from_secs(3), media_task)
            .await
            .unwrap()
            .unwrap()
            .err()
            .unwrap()
            .code,
        "CANCELLED"
    );
    server.abort();
}

#[tokio::test]
async fn group_controls_resolver_candidates_and_releases_old_sessions() {
    let dir = tempfile::tempdir().unwrap();
    let m = Arc::new(PluginManager::open(dir.path().into()).unwrap());
    let code = source("fixture.source").replace(
        "url:'https://fixture.invalid/movie.mp4',format:'progressive'",
        "kind:'page',url:'https://page.invalid/watch'",
    );
    m.import_code(code, None, false).await.unwrap();
    for id in ["fixture.ra", "fixture.rb"] {
        let code = format!(
            r#"export const meta={{id:"{id}",name:"Resolver",version:"1.0.0",protocol:1,kind:"resolver",matches:["page.invalid"]}};
export default hg=>({{resolver:{{resolve(){{return {{streams:[{{url:"https://fixture.invalid/movie.mp4",format:"progressive"}}]}};}}}}}});"#
        );
        assert_eq!(
            m.import_code(code, None, false).await.unwrap().status,
            "ready"
        );
    }
    let a = ["fixture.source", "fixture.ra"];
    let b = ["fixture.source", "fixture.rb"];
    let params = json!({"mediaId":"one","episodeId":"ep","reason":"play"});
    m.set_groups(groups(Some("learn"), &a, &b)).await.unwrap();
    let first = m
        .prepare_media("fixture.source", params.clone(), 0, None, "first".into())
        .await
        .unwrap();
    assert_eq!(first.provider_id, "fixture.ra");
    assert_eq!(
        first.choices["resolverRoute"]["resolvers"]
            .as_array()
            .unwrap()
            .len(),
        1
    );
    m.set_groups(groups(Some("learn"), &a, &b)).await.unwrap();
    assert!(m.sessions.activity(&first.session_id, false, None).is_ok());
    let image = m
        .prepare_assets(
            "fixture.ra",
            vec![json!("https://fixture.invalid/cover.jpg")],
        )
        .await
        .unwrap();
    m.set_groups(groups(Some("fun"), &a, &b)).await.unwrap();
    assert!(m.sessions.activity(&first.session_id, false, None).is_err());
    assert_eq!(
        reqwest::get(&first.url).await.unwrap().status().as_u16(),
        404
    );
    assert_eq!(
        reqwest::get(image["urls"][0].as_str().unwrap())
            .await
            .unwrap()
            .status()
            .as_u16(),
        404
    );
    assert!(m.prepare_assets("fixture.ra", vec![]).await.is_err());
    let second = m
        .prepare_media("fixture.source", params.clone(), 0, None, "second".into())
        .await
        .unwrap();
    assert_eq!(second.provider_id, "fixture.rb");
    let error = m
        .prepare_media(
            "fixture.source",
            params,
            0,
            Some("fixture.ra".into()),
            "forced".into(),
        )
        .await
        .err()
        .unwrap();
    assert_eq!(error.code, "UNSUPPORTED");
    assert!(ipc::dispatch(
        &m,
        "resolver.preferences.set".into(),
        json!({"host":"page.invalid","pluginId":"fixture.ra"})
    )
    .await
    .is_err());
}
