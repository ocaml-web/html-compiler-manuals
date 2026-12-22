let ( // ) = Filename.concat

let has_motif_suffix name =
  try ignore (Str.search_forward (Str.regexp_string "_motif.") name 0); true
  with Not_found -> false

let omitted_root_entry name =
  name = "manual.html" ||
  name = "manual.css" ||
  name = "scroll.js" ||
  name = "navigation.js" ||
  name = "colour-logo.svg" ||
  name = "favicon.ico" ||
  name = "libref" ||
  name = "compilerlibref" ||
  name = "api" ||
  name = "fonts" ||
  name = "htmlman" ||
  String.starts_with ~prefix:"manual.h" name ||
  has_motif_suffix name

let rec copy_tree ?(filter = fun _ -> true) src dst =
  let stat = Unix.lstat src in
  match stat.Unix.st_kind with
  | Unix.S_DIR ->
      Fs.mkdir_p dst;
      Sys.readdir src |> Array.iter (fun name ->
          if filter name then copy_tree (src // name) (dst // name))
  | Unix.S_REG -> Fs.copy_file src dst
  | Unix.S_LNK -> failwith ("refusing to copy symlink from source tree: " ^ src)
  | _ -> ()

let copy_manual_tree src dst =
  Fs.mkdir_p dst;
  Sys.readdir src |> Array.iter (fun name ->
      if not (omitted_root_entry name) then
        copy_tree ~filter:(fun child ->
            child <> "fonts" && child <> "htmlman" && child <> "libref" &&
            child <> "compilerlibref" && child <> "api") (src // name) (dst // name))

let absolute path =
  if Filename.is_relative path then Filename.concat (Sys.getcwd ()) path else path

let build_tree ~src ~dst ~reference_root cfg =
  if not (Sys.file_exists (src // "index.html")) then failwith ("source manual not found: " ^ src);
  copy_manual_tree src dst;
  if Sys.file_exists (src // "libref") then copy_tree (src // "libref") (dst // "api");
  if cfg.Version_config.has_compilerlibref && Sys.file_exists (src // "compilerlibref") then
    copy_tree (src // "compilerlibref") (dst // "api" // "compilerlibref");
  let legacy_css =
    if Sys.file_exists (src // "manual.css") then Fs.read_file (src // "manual.css") else "" in
  Assets.install_reference ~reference_root ~dst ~has_compilerlibref:cfg.Version_config.has_compilerlibref ~legacy_css;
  Manual.process_all ~src ~dst cfg;
  Api.process_all ~src ~dst cfg;
  Manual.repair_local_links dst

let run ~version ~src ~dst ~reference_root =
  let cfg = Version_config.for_version version in
  let src = absolute src and dst = absolute dst and reference_root = absolute reference_root in
  if not (Sys.file_exists src) then failwith ("source directory does not exist: " ^ src);
  if not (Sys.file_exists (reference_root // Version_config.reference_version // "manual.css")) then
    failwith ("reference assets not found under " ^ reference_root);
  if src = dst then failwith "source and destination must differ; use --in-place for a verified swap";
  let parent = Filename.dirname dst in
  Fs.mkdir_p parent;
  let stage_root = parent // (".bringup-stage-" ^ string_of_int (Unix.getpid ())) in
  let staged = stage_root // version in
  Fs.remove_tree stage_root;
  Fs.mkdir_p stage_root;
  let keep_stage = ref false in
  Fun.protect
    ~finally:(fun () -> if not !keep_stage && Sys.file_exists stage_root then Fs.remove_tree stage_root)
    (fun () ->
      build_tree ~src ~dst:staged ~reference_root cfg;
      let errors = Verify.verify staged in
      if errors <> [] then begin
        keep_stage := true;
        failwith (Printf.sprintf "verification failed for %s (staged output at %s):\n%s"
          version staged (String.concat "\n" errors))
      end;
      Fs.remove_tree dst;
      Unix.rename staged dst);
  dst
