open Soup

let ( // ) = Filename.concat
let months = ["January"; "February"; "March"; "April"; "May"; "June"; "July"; "August"; "September"; "October"; "November"; "December"]

let save_soup path soup = Fs.write_file path (Soup.to_string soup)

let safe_text node = Soup.texts node |> String.concat " " |> String.trim
let href node = Soup.attribute "href" node |> Option.value ~default:""

let after_marker text markers =
  let matches = List.filter_map (fun marker ->
      try Some (Str.search_forward (Str.regexp_string marker) text 0, String.length marker)
      with Not_found -> None) markers in
  match List.sort compare matches with
  | (index, length) :: _ -> String.sub text (index + length) (String.length text - index - length) |> String.trim
  | [] -> text

(* Separators Hevea puts between a section number and its title: an em space,
   a three-per-em space followed by a zero-width joiner, or a plain space. *)
let number_separators = ["\u{2003}"; "\u{2004}\u{200D}"; " "]

let clean_nav_title title =
  let title = String.trim title in
  if String.starts_with ~prefix:"Part" title || String.starts_with ~prefix:"Chapter" title then
    after_marker (after_marker title number_separators) number_separators
  else if String.length title > 0 && title.[0] >= '0' && title.[0] <= '9' then
    after_marker title number_separators
  else title

let title_table toc =
  let table = Hashtbl.create 128 in
  toc $$ "li.li-toc" |> to_list |> List.iter (fun li ->
      match li $? "> a[href]" with
      | None -> ()
      | Some a ->
          let file = href a |> String.split_on_char '#' |> List.hd in
          if file <> "" && not (Hashtbl.mem table file) then
            Hashtbl.add table file (clean_nav_title (safe_text a)));
  Hashtbl.replace table "index.html" "The OCaml Manual";
  table


let first_link_with_text soup expected =
  soup $$ "a[href]" |> to_list
  |> List.find_opt (fun node -> String.trim (Soup.leaf_text node |> Option.value ~default:"") = expected)

let toc_selector cfg = match cfg.Version_config.toc_kind with
  | Version_config.Ul_toc -> "ul.toc"
  | Version_config.Ul_ftoc -> "ul.ftoc1"

let append_list_items destination source =
  Soup.children source |> elements |> to_list
  |> List.iter (fun item -> if Soup.name item = "li" then Soup.append_child destination item)

let clean_ref_link link =
  if String.starts_with ~prefix:"libref/" link then "api/" ^ String.sub link 7 (String.length link - 7)
  else if String.starts_with ~prefix:"compilerlibref/" link then
    "api/compilerlibref/" ^ String.sub link 15 (String.length link - 15)
  else link

let rewrite_api_links soup =
  soup $$ "a[href]" |> to_list |> List.iter (fun anchor ->
      let before = href anchor in
      let after = clean_ref_link before in
      if before <> after then Soup.set_attribute "href" after anchor)

let clean_title soup file =
  let title = match soup $? "title" with
    | Some title -> safe_text title
    | None -> Filename.remove_extension file in
  let title = if file = "index.html" || file = "manual001.html" then "The OCaml Manual" else title in
  (match soup $? "title" with
   | Some old -> Soup.replace old (Soup.create_element "title" ~inner_text:("OCaml - " ^ title))
   | None ->
       (match soup $? "head" with
        | Some head -> Soup.append_child head (Soup.create_element "title" ~inner_text:("OCaml - " ^ title))
        | None -> ()));
  title

let normalize_head soup =
  (match soup $? "head" with
   | None -> ()
   | Some head ->
       soup $$ "meta[http-equiv]" |> to_list |> List.iter (fun meta ->
           let value = Soup.attribute "http-equiv" meta |> Option.value ~default:"" |> String.lowercase_ascii in
           if value = "content-type" then Soup.delete meta);
       if not (Html.exists soup "meta[charset]") then
         Soup.prepend_child head (Soup.create_element "meta" ~attributes:["charset", "UTF-8"]);
       soup $$ "link[rel=stylesheet]" |> to_list |> List.iter (fun link ->
           match Soup.attribute "href" link with
           | Some "manual.css" -> ()
           | _ -> Soup.delete link);
       if not (Html.exists soup "link[rel=stylesheet][href='manual.css']") then
         Soup.append_child head (Soup.create_element "link"
           ~attributes:["rel", "stylesheet"; "type", "text/css"; "href", "manual.css"]);
       soup $$ "script" |> to_list |> List.iter (fun script ->
           match Soup.attribute "src" script with
           | Some ("scroll.js" | "navigation.js") -> Soup.delete script
           | Some src when String.starts_with ~prefix:"http" src -> Soup.delete script
           | _ -> ());
       List.iter (fun src -> Soup.append_child head (Soup.create_element "script" ~attributes:["src", src]))
         ["scroll.js"; "navigation.js"];
       soup $$ "link[rel*=icon]" |> to_list |> List.iter Soup.delete;
       Soup.append_child head (Soup.create_element "link"
         ~attributes:["rel", "shortcut icon"; "type", "image/x-icon"; "href", "favicon.ico"]))

let extracted_date_and_copyright maintitle =
  let text_nodes = Soup.texts maintitle |> List.map String.trim |> List.filter (( <> ) "") in
  let normalize_spaces text =
    text
    |> Str.global_replace (Str.regexp_string "\u{2003}") " "
    |> Str.global_replace (Str.regexp_string "\u{2004}\u{200D}") " "
    |> Str.global_replace (Str.regexp_string "\u{2002}") " "
    |> String.trim in
  let date = List.find_opt
      (fun text -> List.exists (fun month -> String.starts_with ~prefix:month text) months)
      text_nodes |> Option.map normalize_spaces in
  let copyright =
    match List.find_index (fun text -> String.starts_with ~prefix:"Copyright" text) text_nodes with
    | None -> None
    | Some index ->
        text_nodes |> List.filteri (fun i _ -> i >= index)
        |> String.concat " " |> normalize_spaces |> Option.some in
  let authors =
    match List.find_index (fun text -> String.starts_with ~prefix:"Xavier Leroy" text) text_nodes with
    | None -> None
    | Some index ->
        let rest = text_nodes |> List.filteri (fun i _ -> i >= index)
          |> List.take_while (fun text ->
              not (String.starts_with ~prefix:"Copyright" text) &&
              not (List.exists (fun month -> String.starts_with ~prefix:month text) months)) in
        let combined = String.concat " " rest |> normalize_spaces in
        if combined = "" then None else Some combined in
  date, copyright, authors

let convert_index config soup =
  let title = match soup $? config.Version_config.index_title_selector with
    | None -> None
    | Some source ->
        let date, copyright, authors = extracted_date_and_copyright source in
        let maintitle = Soup.create_element "div" ~class_:"maintitle" in
        let h1 = Soup.create_element "h1" in
        Soup.append_child h1 (Soup.create_element "span" ~inner_text:"The OCaml system");
        Soup.append_child h1 (Soup.create_text (" release " ^ config.version));
        let h3 = Soup.create_element "h3" ~inner_text:(Option.value ~default:"" date) in
        Soup.append_child maintitle h1;
        Soup.append_child maintitle h3;
        Soup.replace source maintitle;
        Some (maintitle, copyright, authors)
  in
  (* Render the archive links in the same compact block as current manuals. *)
  soup $$ "blockquote.quote" |> to_list |> List.iter (fun quote ->
      (match quote $? "a[href]" with
       | Some _ when String.length (safe_text quote) >= 30 &&
                     (try ignore (Str.search_forward (Str.regexp_string "This manual is also available") (safe_text quote) 0); true with Not_found -> false) ->
           soup $$ "svg" |> to_list |> List.iter Soup.delete;
           Soup.set_name "div" quote;
           Soup.set_attribute "class" "maintitle" quote;
           Soup.prepend_child quote (Soup.create_element "br")
       | Some _ -> ()
       | None -> Soup.delete quote));
  (match title with
   | Some (_, copyright, authors_text) ->
       (match soup $? "body" with
        | None -> ()
        | Some body ->
            let authors = Soup.create_element "span" ~class_:"authors"
                ~inner_text:(Option.value ~default:"Xavier Leroy, Damien Doligez, Alain Frisch, Jacques Garrigue, Didier Rémy and Jérôme Vouillon" authors_text) in
            Soup.append_child body authors;
            (match copyright with
             | Some text -> Soup.append_child body (Soup.create_element "div" ~class_:"copyright" ~inner_text:text)
             | None -> ()))
   | None -> ());
  (* Remove Hevea's trailing translation footer. *)
  soup $$ "blockquote" |> to_list |> List.iter Soup.delete

let nav_entries toc file =
  let entries =
    toc $$ "li.li-toc" |> to_list
    |> List.find_opt (fun item ->
        match item $? "a[href]" with
        | None -> false
        | Some link ->
            let target = href link |> String.split_on_char '#' |> List.hd in
            target = file)
  in
  match entries with
  | None -> "", []
  | Some chapter ->
      let rec find_part item = match Soup.parent item with
        | None -> None
        | Some parent ->
            if Soup.name parent = "ul" then
              (match Soup.parent parent with
               | Some candidate when Soup.name candidate = "li" && List.mem "li-toc" (Soup.classes candidate) ->
                   (match Soup.parent candidate with
                    | Some grand when Soup.name grand = "ul" -> (match Soup.parent grand with Some p when Soup.name p = "li" -> Some p | _ -> None)
                    | _ -> None)
               | _ -> find_part parent)
            else find_part parent
      in
      let part = find_part chapter in
      match part with
      | None -> "", []
      | Some part ->
          let part_title = match part $? "a[href]" with Some a -> safe_text a | None -> "" in
          let part_title = clean_nav_title part_title in
          let list = part $$ "> ul > li.li-toc" |> to_list |> List.filter_map (fun li ->
              match li $? "> a[href]" with
              | None -> None
              | Some a ->
                  let target = href a |> String.split_on_char '#' |> List.hd in
                  let label = safe_text a |> String.trim in
                  let label = clean_nav_title label in
                  if target = "" then None else Some (target, label, target = file)) in
          part_title, list

let create_sidebar cfg css_rules file title page_toc global_toc index_links =
  let header = Soup.create_element "header" ~id:"sidebar" in
  let logo = Soup.parse {|<nav class="toc brand"><a class="brand" href="https://ocaml.org/"><img src="colour-logo.svg" class="svg" alt="OCaml"></a></nav>|} in
  (match logo $? "nav" with Some logo -> Soup.append_child header logo | None -> ());
  let nav = Soup.create_element "nav" ~class_:"toc" in
  let version = Soup.create_element "div" ~class_:"toc_version" in
  Soup.append_child version (Soup.create_element "a" ~id:"version-select" ~inner_text:("Version " ^ cfg.Version_config.version)
    ~attributes:["href", "https://ocaml.org/releases/"]);
  Soup.append_child nav version;
  let ul = Soup.create_element "ul" in
  let top = Soup.create_element "li" ~class_:"top" in
  Soup.append_child top (Soup.create_element "a" ~inner_text:title ~attributes:["href", "#"]);
  Soup.append_child ul top;
  if file = "index.html" || file = "manual001.html" then begin
    (match first_link_with_text index_links "Foreword" with
     | Some a -> let li = Soup.create_element "li" in Soup.append_child li (Soup.create_element "a" ~inner_text:"Foreword" ~attributes:["href", clean_ref_link (href a)]); Soup.append_child ul li
     | None -> ());
    (match first_link_with_text index_links "Index of keywords" with
     | Some a -> let li = Soup.create_element "li" in Soup.append_child li (Soup.create_element "a" ~inner_text:"Index of keywords" ~attributes:["href", clean_ref_link (href a)]); Soup.append_child ul li
     | None -> ());
    let api_li = Soup.create_element "li" in
    Soup.append_child api_li (Soup.create_element "a" ~inner_text:"OCaml API" ~attributes:["href", "api/index.html"]);
    Soup.append_child ul api_li;
    if cfg.Version_config.has_compilerlibref then begin
      let compiler_li = Soup.create_element "li" in
      Soup.append_child compiler_li (Soup.create_element "a" ~inner_text:"OCaml Compiler API" ~attributes:["href", "api/compilerlibref/index.html"]);
      Soup.append_child ul compiler_li
    end;
    (match global_toc $? (toc_selector cfg) with
     | Some contents ->
         (* The global table of contents comes from the raw source page, so its
            Hevea classes still need the same normalization as page content. *)
         let clone = Soup.parse (Soup.to_string contents) in
         Css_normalize.normalize_classes css_rules clone;
         if cfg.Version_config.legacy_hevea_tags then Css_normalize.normalize_legacy clone;
         rewrite_api_links clone;
         (match clone $? (toc_selector cfg) with Some clone -> append_list_items ul clone | None -> ())
     | None -> ())
  end else begin
    let backlink = Soup.create_element "div" ~class_:"toc_title" in
    Soup.append_child backlink (Soup.create_element "a" ~inner_text:"< The OCaml Manual" ~attributes:["href", "index.html"]);
    Soup.append_child nav backlink;
    (match page_toc with
     | Some contents ->
         let clone = Soup.parse (Soup.to_string contents) in
         rewrite_api_links clone;
         (match clone $? "ul" with Some clone -> append_list_items ul clone | None -> ())
     | None -> ())
  end;
  Soup.append_child nav ul;
  Soup.append_child header nav;
  header

let add_prompt soup =
  soup $$ ".caml-input" |> to_list |> List.iter (fun block ->
      let has_prompt = Html.exists block ".ocamlprompt" || String.starts_with ~prefix:"#" (safe_text block) in
      if not has_prompt then
        Soup.prepend_child block (Soup.create_element "span" ~class_:"ocamlprompt" ~inner_text:"#"))

let update_navigation soup titles src =
  soup $$ "hr" |> to_list |> List.iter Soup.delete;
  let links = soup $$ "a" |> to_list in
  let nav_links = List.filter_map (fun anchor ->
      match anchor $? "img[alt]" with
      | Some img ->
          let alt = Soup.attribute "alt" img |> Option.value ~default:"" in
          if List.mem alt ["Previous"; "Up"; "Next"] then Some (anchor, img, alt) else None
      | None -> None) links in
  let up = List.filter (fun (_, _, alt) -> alt = "Up") nav_links in
  List.iter (fun (anchor, _, _) -> Soup.delete anchor) up;
  let kept = List.filter_map (fun alt ->
      let matches = List.filter (fun (_, _, value) -> value = alt) nav_links in
      match matches with
      | [] -> None
      | [_] -> Some (List.hd matches)
      | _ ->
          let last = List.hd (List.rev matches) in
          List.iter (fun (anchor, _, _) -> Soup.delete anchor)
            (List.filter (fun item -> item != last) matches);
          Some last)
      ["Previous"; "Next"] in
  let kept = List.filter (fun (anchor, _, _) ->
      let destination = href anchor |> String.split_on_char '#' |> List.hd in
      if destination = "" || Sys.file_exists (src // destination) then true
      else (Soup.delete anchor; false)) kept in
  match kept with
  | [] -> ()
  | _ ->
      let container = Soup.create_element "div" ~class_:"bottom-navigation" in
      List.iter (fun (anchor, img, alt) ->
          let destination = href anchor |> String.split_on_char '#' |> List.hd in
          let label = Option.value ~default:destination (Hashtbl.find_opt titles destination) in
          Soup.replace img (Soup.create_text (if alt = "Previous" then "« " ^ label else label ^ " »"));
          Soup.add_class (String.lowercase_ascii alt) anchor;
          Soup.append_child container anchor) kept;
      (match soup $? "body" with Some body -> Soup.append_child body container | None -> ())

let add_part_menu global_toc file body =
  let part_title, chapters = nav_entries global_toc file in
  if chapters <> [] then begin
    let menu = Soup.create_element "ul" ~id:"part-menu" in
    List.iter (fun (target, label, active) ->
        let li = Soup.create_element "li" in
        if active then Soup.add_class "active" li;
        Soup.append_child li (Soup.create_element "a" ~inner_text:label ~attributes:["href", target]);
        Soup.append_child menu li) chapters;
    let title_nav = Soup.create_element "nav" ~id:"part-title" ~inner_text:part_title in
    Soup.prepend_child title_nav (Soup.create_element "span" ~inner_text:"☰");
    Soup.append_child body title_nav;
    Soup.append_child body menu
  end

let process_one ~src ~dst cfg global_toc index_links titles css_rules file =
  let soup = Html.read cfg.Version_config.encoding (src // file) in
  let title = clean_title soup file in
  Css_normalize.normalize_classes css_rules soup;
  if cfg.Version_config.legacy_hevea_tags then Css_normalize.normalize_legacy soup;
  rewrite_api_links soup;
  normalize_head soup;
  soup $$ ".font-it" |> to_list |> List.iter (fun authors ->
      let text = safe_text authors |> String.lowercase_ascii in
      if (try ignore (Str.search_forward (Str.regexp_string "written by") text 0); true with Not_found -> false) then begin
        Soup.delete authors;
        Soup.add_class "authors" authors;
        match soup $? "body" with Some body -> Soup.append_child body authors | None -> ()
      end);
  if file = "index.html" then convert_index cfg soup;
  add_prompt soup;
  update_navigation soup titles src;
  (match soup $? "body" with
   | None -> ()
   | Some body ->
       Soup.set_name "div" body;
       Soup.add_class "content" body;
       Soup.add_class "manual" body;
       if file = "index.html" then Soup.add_class "index" body;
       let outer = Soup.create_element "body" in
       Soup.wrap body outer;
       let original = Soup.children body |> to_list in
       let section = Soup.create_element "section" ~id:"section" in
       List.iter (fun node -> Soup.delete node; Soup.append_child section node) original;
       let button = Soup.create_element "div" ~id:"sidebar-button" in
       Soup.append_child button (Soup.create_element "span" ~inner_text:"☰");
       Soup.append_child body button;
       add_part_menu global_toc file body;
       let page_toc =
         match section $? "ul" with
         | Some ul when not (List.mem "ftoc" (Soup.classes ul)) -> Some ul
         | _ -> None in
       let sidebar = create_sidebar cfg css_rules file title page_toc global_toc index_links in
       Soup.append_child body sidebar;
       Soup.append_child body (Soup.create_element "a" ~id:"start-section");
       Soup.append_child body section);
  save_soup (dst // file) soup

let process_all ~src ~dst cfg =
  let css_rules =
    if Sys.file_exists (src // "manual.css") then Css_normalize.parse_css (Fs.read_file (src // "manual.css"))
    else [] in
  let global_toc = Html.read cfg.Version_config.encoding (src // "manual001.html") in
  let index_links = Html.read cfg.Version_config.encoding (src // "index.html") in
  let titles = title_table global_toc in
  Sys.readdir src |> Array.to_list
  |> List.filter (fun file -> Filename.extension file = ".html" && file <> "manual.html")
  |> List.iter (process_one ~src ~dst cfg global_toc index_links titles css_rules)

let normalize_parts path =
  String.split_on_char '/' path
  |> List.fold_left (fun parts component ->
      match component, parts with
      | ("" | "."), _ -> parts
      | "..", _ :: rest -> rest
      | "..", [] -> [".."]
      | _, _ -> parts @ [component]) []

let relative_path from_dir to_file =
  let from_parts = normalize_parts from_dir and to_parts = normalize_parts to_file in
  let rec common left right = match left, right with
    | a :: xs, b :: ys when a = b -> common xs ys
    | _ -> left, right in
  let up, down = common from_parts to_parts in
  let ups = List.init (List.length up) (fun _ -> "..") in
  String.concat "/" (ups @ down)

let repair_local_links root =
  let files = Fs.html_files root in
  let relative_to_root file = String.sub file (String.length root + 1) (String.length file - String.length root - 1) in
  let anchor_pages = Hashtbl.create 256 in
  List.iter (fun file ->
      let relative = relative_to_root file in
      let ids = Html.anchors (Soup.parse (Fs.read_file file)) in
      List.iter (fun id ->
          let previous = Option.value ~default:[] (Hashtbl.find_opt anchor_pages id) in
          if not (List.mem relative previous) then Hashtbl.replace anchor_pages id (relative :: previous)) ids)
    files;
  let index_page = Soup.parse (Fs.read_file (root // "index.html")) in
  let keyword_target =
    index_page $$ "a[href]" |> to_list
    |> List.find_opt (fun link -> safe_text link = "Index of keywords")
    |> Option.map (fun link -> href link) in
  List.iter (fun file ->
      let page = Soup.parse (Fs.read_file file) in
      let current = relative_to_root file in
      let current_dir = Filename.dirname current in
      page $$ "a[href]" |> to_list |> List.iter (fun link ->
          let original = href link in
          if Url.is_local original then begin
            let target, fragment = Url.split original in
            let target = Url.decode_percent target in
            let path = if target = "" then current else Filename.concat current_dir target in
            let full_path = root // path in
            if not (Sys.file_exists full_path) then begin
              let replacement =
                match fragment with
                | Some raw_fragment ->
                    let decoded = Url.decode_percent raw_fragment in
                    (match Hashtbl.find_opt anchor_pages decoded with
                     | Some candidates -> List.hd (List.sort compare candidates)
                     | None -> "")
                | None when safe_text link = "Index of keywords" -> Option.value ~default:"" keyword_target
                | None when String.starts_with ~prefix:"api/compilerlibref/" original ->
                    if Sys.file_exists (root // "api/compilerlibref/index.html") then "api/compilerlibref/index.html" else "api/index.html"
                | None when String.starts_with ~prefix:"api/" original -> "api/index.html"
                | _ -> "" in
              if replacement <> "" then begin
                let relative = relative_path current_dir replacement in
                let replacement = match fragment with Some fragment -> relative ^ "#" ^ fragment | None -> relative in
                Soup.set_attribute "href" replacement link
              end
            end else
              match fragment with
              | Some raw_fragment when Filename.check_suffix full_path ".html" ->
                  let decoded = Url.decode_percent raw_fragment in
                  let target = String.concat "/" (normalize_parts path) in
                  (match Hashtbl.find_opt anchor_pages decoded with
                   | Some candidates when not (List.mem target candidates) ->
                       let replacement = List.hd (List.sort compare candidates) in
                       let relative = relative_path current_dir replacement in
                       Soup.set_attribute "href" (relative ^ "#" ^ raw_fragment) link
                   | _ -> ())
              | _ -> ()
          end);
      Fs.write_file file (Soup.to_string page)) files
