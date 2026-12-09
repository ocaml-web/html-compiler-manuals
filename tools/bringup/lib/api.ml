open Soup

let ( // ) = Filename.concat

let read_html = Html.read Version_config.Iso_8859_1

let text node = Soup.texts node |> String.concat "" |> String.trim

let update_head soup =
  match soup $? "head" with
  | None -> ()
  | Some head ->
      soup $$ "meta[http-equiv]" |> to_list |> List.iter Soup.delete;
      soup $$ "meta[charset]" |> to_list |> List.iter Soup.delete;
      Soup.prepend_child head (Soup.create_element "meta" ~attributes:["charset", "UTF-8"]);
      soup $$ "link[rel=stylesheet]" |> to_list |> List.iter Soup.delete;
      Soup.append_child head (Soup.create_element "link"
        ~attributes:["rel", "stylesheet"; "type", "text/css"; "href", "style.css"]);
      soup $$ "script" |> to_list |> List.iter (fun script ->
          match Soup.attribute "src" script with Some _ -> Soup.delete script | None -> ());
      List.iter (fun src -> Soup.append_child head (Soup.create_element "script" ~attributes:["src", src]))
        ["search.js"; "scroll.js"; "navigation.js"];
      soup $$ "link[rel*=icon]" |> to_list |> List.iter Soup.delete;
      Soup.append_child head (Soup.create_element "link"
        ~attributes:["rel", "shortcut icon"; "type", "image/x-icon"; "href", "favicon.ico"])

let js_string value =
  let buffer = Buffer.create (String.length value + 8) in
  Buffer.add_char buffer '"';
  String.iter (function
    | '"' -> Buffer.add_string buffer "\\\""
    | '\\' -> Buffer.add_string buffer "\\\\"
    | '\n' -> Buffer.add_string buffer "\\n"
    | '\r' -> Buffer.add_string buffer "\\r"
    | '\t' -> Buffer.add_string buffer "\\t"
    | c when Char.code c < 0x20 -> Buffer.add_string buffer (Printf.sprintf "\\u%04x" (Char.code c))
    | c -> Buffer.add_char buffer c) value;
  Buffer.add_char buffer '"';
  Buffer.contents buffer

let one_line value =
  String.map (function '\n' | '\r' | '\t' -> ' ' | c -> c) value
  |> Str.global_replace (Str.regexp "  +") " "
  |> String.trim

let module_cache : (string, Soup.soup Soup.node) Hashtbl.t = Hashtbl.create 128
let span_cache : (string, Soup.element Soup.node list) Hashtbl.t = Hashtbl.create 128

let module_spans path =
  match Hashtbl.find_opt span_cache path with
  | Some spans -> spans
  | None ->
      let soup =
        match Hashtbl.find_opt module_cache path with
        | Some soup -> soup
        | None -> let soup = read_html path in Hashtbl.add module_cache path soup; soup in
      let spans = soup $$ "pre span" |> to_list in
      Hashtbl.add span_cache path spans;
      spans

let signature src_dir module_href id_name =
  let filename = String.split_on_char '#' module_href |> List.hd in
  let path = src_dir // filename in
  if not (Sys.file_exists path) then None
  else
    let element = module_spans path
      |> List.find_opt (fun span -> Soup.attribute "id" span = Some id_name) in
    match element with
    | None -> None
    | Some span ->
        let rec find_pre node =
          match Soup.parent node with
          | None -> None
          | Some parent -> if Soup.name parent = "pre" then Some parent else find_pre parent
        in
        (match find_pre span with
         | None -> None
         | Some pre ->
             (match pre $? "code.type" with
              | None -> None
              | Some code ->
                  let html = Soup.to_string code |> one_line in
                  let plain = text code |> one_line in
                  Some (html, plain)))

let rewrite_missing_nested_modules api_dir soup =
  let page_ids : (string, string list) Hashtbl.t = Hashtbl.create 32 in
  let ids file =
    match Hashtbl.find_opt page_ids file with
    | Some ids -> ids
    | None ->
        let page = read_html (api_dir // file) in
        let ids = page $$ "*[id]" |> to_list |> List.filter_map (fun node -> Soup.attribute "id" node) in
        Hashtbl.add page_ids file ids;
        ids in
  soup $$ "a[href]" |> to_list |> List.iter (fun anchor ->
      let target = Soup.attribute "href" anchor |> Option.value ~default:"" in
      if Filename.check_suffix target ".html" && not (Sys.file_exists (api_dir // target)) then begin
        let stem = String.sub target 0 (String.length target - 5) in
        let parts = String.split_on_char '.' stem in
        let rec find_existing prefix suffix best =
          match suffix with
          | [] | [_] -> best
          | segment :: rest ->
              let candidate = String.concat "." (prefix @ [segment]) ^ ".html" in
              let best =
                if Sys.file_exists (api_dir // candidate) then begin
                  let id = "MODULE" ^ List.hd rest in
                  Some (candidate, if List.mem id (ids candidate) then Some id else None)
                end
                else best in
              find_existing (prefix @ [segment]) rest best
        in
        match find_existing [] parts None with
        | Some (file, Some id) -> Soup.set_attribute "href" (file ^ "#" ^ id) anchor
        | Some (file, None) -> Soup.set_attribute "href" file anchor
        | None -> ()
      end)

let make_index src_dir output_path =
  let path = src_dir // "index_values.html" in
  if not (Sys.file_exists path) then ()
  else begin
    let soup = read_html path in
    let rows = soup $$ "table tr" |> to_list |> List.filter_map (fun row ->
        match row $$ "td" |> to_list with
        | [value_cell; info_cell] ->
            let anchors = value_cell $$ "> a[href]" |> to_list in
            (match anchors with
             | value_anchor :: module_anchor :: _ ->
                 let module_name = text module_anchor in
                 let module_href = Soup.attribute "href" module_anchor |> Option.value ~default:"" in
                 let value_name = text value_anchor in
                 let value_href = Soup.attribute "href" value_anchor |> Option.value ~default:"" in
                 let info = match info_cell $? "div.info" with
                   | Some info -> Soup.to_string info |> one_line, text info |> one_line
                   | None -> "", "" in
                 let sig_data =
                   match String.split_on_char '#' value_href with
                   | [_file; id] -> signature src_dir module_href id
                   | _ -> None in
                 Some [module_name; module_href; value_name; value_href; fst info; snd info;
                       (match sig_data with Some (html, _) -> html | None -> "");
                       (match sig_data with Some (_, plain) -> plain | None -> "")]
             | _ -> None)
        | _ -> None) in
    let output = Buffer.create (List.length rows * 120) in
    Buffer.add_string output "var GENERAL_INDEX = [\n";
    List.iter (fun row ->
        Buffer.add_string output "[";
        Buffer.add_string output (String.concat ", " (List.map js_string row));
        Buffer.add_string output "],\n") rows;
    Buffer.add_string output "];\n";
    Fs.write_file output_path (Buffer.contents output)
  end

let search_widget () =
  let widget = Soup.create_element "div" ~class_:"api_search" in
  Soup.append_child widget (Soup.create_element "input"
    ~attributes:["type", "search"; "name", "apisearch"; "id", "api_search";
                 "class", "api_search"; "oninput", "mySearch(false)"; "onkeypress", "this.oninput();";
                 "onclick", "this.oninput();"; "onpaste", "this.oninput();"]);
  let button = Soup.create_element "button"
    ~attributes:["onclick", "mySearch(false)"; "style", "cursor:pointer"] in
  Soup.append_child button (Soup.create_text "Search ");
  Soup.append_child button (Soup.create_element "span" ~attributes:["aria-hidden", "true"] ~inner_text:"🔎");
  Soup.append_child widget button;
  widget, Soup.create_element "div" ~id:"search_results"

let add_sidebar soup body title version path_prefix is_index =
  let header = Soup.create_element "header" ~id:"sidebar" in
  let logo = Soup.create_element "nav" ~class_:"toc brand" in
  let logo_link = Soup.create_element "a" ~class_:"brand"
      ~attributes:["href", path_prefix ^ "index.html"] in
  Soup.append_child logo_link (Soup.create_element "img"
    ~attributes:["src", "colour-logo.svg"; "class", "svg"; "alt", "OCaml"]);
  Soup.append_child logo logo_link;
  Soup.append_child header logo;
  let nav = Soup.create_element "nav" ~class_:"toc" in
  let version_div = Soup.create_element "div" ~class_:"toc_version" in
  let api_name = if title = "" then "OCaml" else "OCaml Compiler" in
  Soup.append_child version_div (Soup.create_element "a" ~id:"version-select"
    ~attributes:["href", "https://ocaml.org/releases/"] ~inner_text:(api_name ^ " API Version " ^ version));
  Soup.append_child nav version_div;
  let toc_title = Soup.create_element "div" ~class_:"toc_title" in
  let back = Soup.create_element "a" ~inner_text:"< The OCaml Manual" ~attributes:["href", path_prefix ^ "index.html"] in
  Soup.append_child toc_title back;
  Soup.append_child nav toc_title;
  let ul = Soup.create_element "ul" in
  if is_index then begin
    let append_index_item label target =
      let li = Soup.create_element "li" in
      Soup.append_child li (Soup.create_element "a" ~inner_text:label ~attributes:["href", target]);
      Soup.append_child ul li in
    (match soup $? "ul.indexlist" with
     | Some indexlist ->
         let clone = Soup.parse (Soup.to_string indexlist) in
         clone $$ "li" |> to_list |> List.iter (fun li -> Soup.append_child ul li);
         Soup.delete indexlist
     | None ->
         soup $$ "head link[rel=Appendix]" |> to_list |> List.iter (fun link ->
             let label = Soup.attribute "title" link |> Option.value ~default:"Index" in
             let target = Soup.attribute "href" link |> Option.value ~default:"index.html" in
             append_index_item label target))
  end;
  let headings = (soup $$ "h2[id]" |> to_list) @ (soup $$ "h3[id]" |> to_list) in
  let current_h2 = ref None in
  List.iter (fun heading ->
      let tag = Soup.name heading in
      if tag = "h2" then begin
        let li = Soup.create_element "li" in
        Soup.append_child li (Soup.create_element "a" ~inner_text:(text heading)
          ~attributes:["href", "#" ^ Option.value ~default:"" (Soup.attribute "id" heading)]);
        Soup.append_child ul li;
        current_h2 := Some li
      end else begin
        let parent_li = match !current_h2 with
          | Some li -> li
          | None -> let li = Soup.create_element "li" in Soup.append_child ul li; current_h2 := Some li; li in
        let nested = match parent_li $? "ul" with
          | Some nested -> nested
          | None -> let nested = Soup.create_element "ul" in Soup.append_child parent_li nested; nested in
        let li = Soup.create_element "li" in
        Soup.append_child li (Soup.create_element "a" ~inner_text:(text heading)
          ~attributes:["href", "#" ^ Option.value ~default:"" (Soup.attribute "id" heading)]);
        Soup.append_child nested li
      end) headings;
  if not is_index then begin
    let general = Soup.create_element "a" ~inner_text:"< General Index" ~attributes:["href", "index.html"] in
    let li = Soup.create_element "li" in
    Soup.append_child li general;
    Soup.prepend_child ul li
  end;
  Soup.append_child nav ul;
  Soup.append_child header nav;
  Soup.prepend_child body header;
  let button = Soup.create_element "div" ~id:"sidebar-button" in
  Soup.append_child button (Soup.create_element "span" ~inner_text:"☰");
  Soup.prepend_child body button;
  if is_index then begin
    let heading = Soup.create_element "h1" ~inner_text:("The " ^ api_name ^ " API") in
    let widget, results = search_widget () in
    Soup.insert_after button heading;
    Soup.insert_after heading widget;
    Soup.insert_after widget results
  end

let html5_doctype html =
  let html = String.trim html in
  let doctype = Str.regexp_case_fold "^<!DOCTYPE[^>]*>" in
  if Str.string_match doctype html 0 then
    Str.replace_first doctype "<!doctype html>" html
  else "<!doctype html>\n" ^ html

let process_html src_dir dst_dir ~version ~title ~path_prefix =
  Sys.readdir src_dir |> Array.to_list
  |> List.filter (fun file -> Filename.extension file = ".html")
  |> List.iter (fun file ->
      let soup = read_html (src_dir // file) in
      update_head soup;
      let page_title =
        match soup $? "title" with
        | Some title_node when text title_node <> "" -> text title_node
        | _ -> if title = "" then "OCaml library" else "OCaml compiler library" in
      (match soup $? "title" with
       | Some title_node -> Soup.replace title_node (Soup.create_element "title" ~inner_text:page_title)
       | None -> ());
      let body = match soup $? "body" with
        | Some body ->
            Soup.set_name "div" body;
            Soup.add_class "api" body;
            Soup.wrap body (Soup.create_element "body");
            body
        | None ->
            let body = Soup.create_element "div" ~class_:"api" in
            (match soup $? "html" with Some html -> Soup.append_child html body | None -> ());
            body in
      body $$ "div.navbar" |> to_list |> List.iter Soup.delete;
      let is_index = file = "index.html" in
      add_sidebar soup body title version path_prefix is_index;
      rewrite_missing_nested_modules src_dir soup;
      Fs.write_file (dst_dir // file) (html5_doctype (Soup.to_string soup)));
  make_index src_dir (dst_dir // "index.js")

let process_all ~src ~dst cfg =
  process_html (src // "libref") (dst // "api")
    ~version:cfg.Version_config.version ~title:"" ~path_prefix:"../";
  if cfg.Version_config.has_compilerlibref then
    process_html (src // "compilerlibref") (dst // "api" // "compilerlibref")
      ~version:cfg.Version_config.version ~title:"Compiler " ~path_prefix:"../../"
