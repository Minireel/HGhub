import 'dart:io';

import 'package:hpp_flutter/hpp_flutter.dart';

import 'smoke.dart' show check;

Future<void> main(List<String> args) async {
  final directory = await Directory.systemTemp.createTemp('hg-search-');
  final host = await Hpp.open(
    directory.path,
    library: File(
      args.isEmpty ? 'rust/target/release/hpp_flutter.dll' : args.single,
    ).absolute.path,
  );
  try {
    final plugin = await host.importCode(r"""
export const meta = {id:'fixture.search',name:'Search',version:'1.0.0',protocol:1};
export default () => ({
  media:{getDetail(){},resolvePlayback(){}},
  search:{
    suggest({query}){return [query+' suggestions'];},
    trending(){return ['popular'];},
    getFilters(){return [{id:'genre',label:'Genre',multiple:true,
      options:[{id:'x',label:'X'},{id:'y',label:'Y'}]}];},
    search({query,filters,cursor}){
      return {items:[{id:cursor || 'first',title:query+' '+(filters?.genre?.join(',') || 'all'),type:'movie'}],
              next:cursor ? null : 'opaque'};
    }
  }
});
""", installOnly: false);
    final id = plugin.id;
    for (final method in ['search', 'suggest', 'getFilters', 'trending']) {
      check(
        plugin.supports('search.$method'),
        'missing $method: ${plugin.data}',
      );
    }
    check(
      (await host.searchSuggestions(id, 'term', host.requestId())).single ==
          'term suggestions',
      'suggest',
    );
    check(
      (await host.searchTrending(id, host.requestId())).single == 'popular',
      'trending',
    );
    final group = (await host.searchFilters(id, host.requestId())).single;
    check(group['multiple'] == true && group['options'].length == 2, 'filters');
    final page = await host.search(id, 'term', host.requestId());
    check(page['items'].single['title'] == 'term all', 'unfiltered');
    final next = await host.search(
      id,
      'term',
      host.requestId(),
      filters: {
        'genre': ['x', 'y'],
      },
      cursor: page['next'],
    );
    check(
      next['items'].single['title'] == 'term x,y' &&
          next['items'].single['id'] == 'opaque',
      'filtered page',
    );
    stdout.writeln('HPP search smoke passed');
  } finally {
    host.dispose();
    await directory.delete(recursive: true);
  }
}
