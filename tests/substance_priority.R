#!/usr/bin/env Rscript
# The registry vocabulary comes first (substance rebuild on the HPC).
#
#   Rscript tests/substance_priority.R
#
# Synthetic fixtures in a temp dir; no network, no model, nothing outside the
# temp dir is written. Covers:
#   L0  deterministic (registry) and human rows beat model answers; a registry
#       entity never loses a merge to a model entity
#   L1  C_mint ref_index answers become the exact registry name and vote exactly
#   L2  the snap ladder: what must snap, and what must NOT
#   L3  adjudication apply: digit clash refused, protected rows untouched
#   check_priority.R / audit_synonyms.R pass on a clean state and fail on each
#       kind of violation

suppressPackageStartupMessages({
  library(dplyr); library(readr); library(tibble); library(purrr); library(stringr)
})
script_path <- local({
  a <- commandArgs(FALSE); hit <- a[grepl("^--file=", a)]
  if (length(hit)) normalizePath(sub("^--file=", "", hit[[1L]]), mustWork = TRUE) else NA_character_
})
root <- if (!is.na(script_path)) normalizePath(file.path(dirname(script_path), "..")) else normalizePath(".")
pp <- function(...) file.path(root, ...)
setwd(root)

failures <- character()
check <- function(cond, msg) {
  if (isTRUE(cond)) cat(sprintf("  ok     %s\n", msg))
  else { cat(sprintf("  FAIL   %s\n", msg)); failures <<- c(failures, msg) }
}

source(pp("helper_scripts", "llm_norm", "registry.R"))
source(pp("helper_scripts", "llm_norm", "retrieve.R"))
source(pp("helper_scripts", "llm_norm", "hpc.R"))
source(pp("helper_scripts", "llm_norm", "consensus.R"))
source(pp("helper_scripts", "substance_norm_pipeline_v2", "substance_common.R"))
source(pp("helper_scripts", "substance_norm_pipeline_v2", "adjudicate_apply.R"))

# Pull one function definition out of a pipeline SCRIPT without running it.
script_fun <- function(file, name, env = globalenv()) {
  ex <- parse(file)
  for (e in ex) {
    if (is.call(e) && identical(as.character(e[[1L]]), "<-") && identical(as.character(e[[2L]]), name)) {
      eval(e, env); return(invisible(get(name, env)))
    }
  }
  stop("no ", name, " in ", file)
}

tmp <- tempfile("su_priority_"); dir.create(tmp)
V2 <- file.path(tmp, "v2"); DATA <- file.path(tmp, "data"); dir.create(V2); dir.create(DATA)

# ── Fixture registry ──────────────────────────────────────────────────────────
reg <- registry_empty()
add <- function(canon, by = "registry") {
  a <- registry_add(reg, canonical = canon, confidence = 1, decided_by = by,
                    model_id = if (by == "registry") "chembl+epar" else "m")
  reg <<- a$registry; a$entity_ids
}
e_par  <- add("Paracetamol");  e_met <- add("Metformin");  e_tac <- add("Tacrolimus")
e_taca <- add("Tacrolimus anhydrous"); e_pem <- add("Pembrolizumab")
e_vbl  <- add("Vinblastine");  e_vcr <- add("Vincristine"); e_cis <- add("Cisplatin")
e_car  <- add("Carboplatin");  e_tozi <- add("Tozinameran"); e_cod <- add("Codeine")
e_kb   <- add("Kbpa-101");     e_ruc_s <- add("Rucaparib camsylate")
e_mod  <- add("Fake new compound", "model"); e_mod2 <- add("Acetaminophen", "model")
e_mod3 <- add("Rucaparib", "model")
aliases <- tribble(
  ~entity_id, ~alias,
  e_par, "acetaminophen", e_par, "dafalgan", e_par, "paracetamolum",
  e_met, "metformin hcl", e_tac, "tacrolimus", e_taca, "tacrolimus",
  e_tozi, "bnt162b2", e_kb, "ar-101", e_vbl, "vinblastine sulfate"
) |> mutate(alias_type = "chembl_synonym", source = "chembl")
write_csv(aliases, file.path(V2, "registry_aliases.csv"))
inn_path <- file.path(tmp, "inn.csv")
write_csv(tibble(chembl_pref_name = "Acetaminophen", inn = "Paracetamol", note = "x"), inn_path)
ix <- snap_index(reg, file.path(V2, "registry_aliases.csv"), inn_path)

asg <- tribble(
  ~raw_substance, ~entity_id, ~decided_by, ~channel,
  "PARACETAMOL 500MG", e_par, "registry", "registry",
  "Metformin", e_met, "registry", "registry",
  "pinned thing", e_cis, "human", "manual",
  "Fake 1", e_mod, "model", "mint",
  "Tylenol", e_mod2, "model", "mint"
) |> mutate(confidence = 1, reason = "x", decided_at_utc = "t", model_id = "m", prompt_version = "v")

cat("\n== L0: protected rows ==\n")
new <- tibble(raw_substance = c("PARACETAMOL 500MG", "Fake 1", "brand new"), entity_id = e_mod,
              confidence = 0.9, channel = "mint", reason = "m", decided_by = "model",
              decided_at_utc = "t", model_id = "q", prompt_version = "v")
out <- suppressMessages(assignments_protect(asg, new, "raw_substance"))
check(out$entity_id[out$raw_substance == "PARACETAMOL 500MG"] == e_par &&
        out$decided_by[out$raw_substance == "PARACETAMOL 500MG"] == "registry",
      "a model answer never replaces a registry row")
check(attr(out, "skipped_protected") == 1L, "the skipped protected row is counted")
check(out$decided_by[out$raw_substance == "Fake 1"] == "model" && nrow(out) == nrow(asg) + 1L,
      "a model row is replaced and a new string added")

cl <- tibble(block_id = "b", cluster_no = 1L, canonical = "Fake new compound",
             raw_substance = c("Metformin", "pinned thing", "zzz"), confidence = 0.9,
             reason = "m", model_id = "q", prompt_version = "v")
built <- suppressMessages(registry_from_clusters(cl, reg, asg, raw_col = "raw_substance"))
a2 <- built$assignments
check(a2$entity_id[a2$raw_substance == "Metformin"] == e_met, "materialise leaves a registry row alone")
check(a2$entity_id[a2$raw_substance == "pinned thing"] == e_cis, "materialise leaves a human row alone")
check(a2$entity_id[a2$raw_substance == "zzz"] == e_mod, "materialise assigns the new string")

m <- tibble(loser_id = c(e_par, e_mod2, e_ruc_s), winner_id = c(e_mod, e_par, e_par),
            reason = "t")
mo <- suppressMessages(registry_apply_merges(reg, asg, m))
live_ids <- registry_live(mo$registry)$entity_id
check(e_par %in% live_ids, "registry -> model merge refused")
check(!e_mod2 %in% live_ids, "model -> registry merge applied")
check(!e_ruc_s %in% live_ids, "registry -> registry merge applied")
check(mo$refused == 1L, "one merge refused")

cat("\n== L0: D_consolidate survivor ==\n")
str_squish <- stringr::str_squish
script_fun(pp("helper_scripts", "substance_norm_pipeline_v2", "D_consolidate.R"), "pick_winner")
check(pick_winner(c("Dafalgan", "Paracetamol"), c(50, 1), c("model", "registry")) == 2L,
      "registry entity survives over a higher-impact model entity")
check(is.na(pick_winner(c("Rucaparib", "Rucaparib camsylate"), c(1, 1), c("model", "registry"))),
      "model INN base vs registry salt is held back")
check(pick_winner(c("Rucaparib camsylate", "Rucaparib"), c(9, 1), c("registry", "registry")) == 2L,
      "INN base still wins between two registry entities")
check(pick_winner(c("Foo", "Foo hydrochloride"), c(1, 9), c("model", "model")) == 1L,
      "model-only families keep the INN-base rule")

cat("\n== L0: A_resolve dedup ==\n")
ALIAS_PATH <- file.path(V2, "registry_aliases.csv"); INN_PATH <- inn_path
REGISTRY_VERSION <- "t"
fold1 <- function(x) tolower(str_squish(stringi::stri_trans_general(x, "Latin-ASCII")))
script_fun(pp("helper_scripts", "substance_norm_pipeline_v2", "A_resolve.R"), "dedup_registry")
r3 <- reg; a3 <- registry_add(r3, canonical = "Metformin", decided_by = "model", confidence = 1)
r3 <- a3$registry
asg3 <- bind_rows(asg, tibble(raw_substance = paste("m", 1:5), entity_id = a3$entity_ids,
                               decided_by = "model", channel = "mint"))
dd <- suppressMessages(dedup_registry(r3, asg3))
check(is.na(dd$registry$merged_into[dd$registry$entity_id == e_met]) &&
        !is.na(dd$registry$merged_into[dd$registry$entity_id == a3$entity_ids]),
      "same-name duplicate: the registry entity survives despite lower impact")
check(!is.na(dd$registry$merged_into[dd$registry$entity_id == e_mod2]),
      "model 'Acetaminophen' is merged into registry Paracetamol by the snap")

cat("\n== EU names (ChEMBL INN for a USAN canonical, inn_names.csv last) ==\n")
CHEMBL_CACHE <- file.path(tmp, "chembl_cache.csv"); INN_CACHE <- file.path(tmp, "chembl_inn_cache.csv")
EU_RENAMES_PATH <- file.path(tmp, "eu_renames.csv")
write_csv(tribble(
  ~alias_clean, ~substance_clean, ~alias_type, ~source,
  "rifampin", "rifampin", "usan", "chembl",          "rifampicin", "rifampin", "ban", "chembl",
  "calcipotriene", "calcipotriene", "usan", "chembl", "cyclosporine", "cyclosporine", "usan", "chembl",
  "ribavirin", "ribavirin", "usan", "chembl",        "tribavirin", "ribavirin", "ban", "chembl",
  "asparaginase", "asparaginase", "usan", "chembl",  "colaspase", "asparaginase", "ban", "chembl",
  "megestrol", "megestrol acetate", "ban", "chembl"), CHEMBL_CACHE)
write_csv(tribble(
  ~substance_clean, ~inn_clean,
  "rifampin", "rifampicin", "calcipotriene", "calcipotriol", "cyclosporine", "ciclosporin",
  "ribavirin", "ribavirin", "megestrol acetate", "megestrol"), INN_CACHE)
script_fun(pp("helper_scripts", "substance_norm_pipeline_v2", "A_resolve.R"), "eu_name_map")
script_fun(pp("helper_scripts", "substance_norm_pipeline_v2", "A_resolve.R"), "apply_inn_names")
r4 <- registry_empty()
for (cn in c("Rifampin", "Betamethasone|calcipotriene", "Cyclosporine", "Ciclosporin",
             "Megestrol acetate", "Acetaminophen", "Ribavirin", "Asparaginase", "Rifampin sodium"))
  r4 <- registry_add(r4, canonical = cn, decided_by = "registry", confidence = 1)$registry
r4 <- suppressMessages(apply_inn_names(r4))
lv <- registry_live(r4)$canonical
check("Rifampicin" %in% lv && !"Rifampin" %in% lv, "USAN canonical renamed to its INN: Rifampin -> Rifampicin")
check("Betamethasone|calcipotriol" %in% lv, "combination component renamed: calcipotriene -> calcipotriol")
check(!"Cyclosporine" %in% lv && sum(lv == "Ciclosporin") == 1L, "rename onto an existing INN entity merges")
check("Megestrol acetate" %in% lv, "a non-USAN pref_name is left alone (salt rollup's job)")
check("Ribavirin" %in% lv && "Asparaginase" %in% lv, "an old BAN is never used (no Tribavirin, no Colaspase)")
check("Paracetamol" %in% lv, "inn_names.csv still applies (Acetaminophen -> Paracetamol)")
check("Rifampicin sodium" %in% lv, "a salt follows its renamed base (Rifampin sodium -> Rifampicin sodium)")

cat("\n== L2: the snap ladder ==\n")
sn <- snap_names(c("Acetaminophen", "Metformin HCl", "Paracetamol 500 mg film-coated tablets",
                   "tacrolimus", "Acetaminophen|Codeine", "paracetamolum", "Dafalgan",
                   "AR101", "metformin hydrochloride", "Pembrolizumabb", "BNT162b1", "Vincristin",
                   "Carboplatin", "Tacrolimus monohydrate", "vinblastine"), ix)
tg <- setNames(sn$target, sn$name); rl <- setNames(sn$rule, sn$name)
check(tg[["Acetaminophen"]] == "Paracetamol", "alias: Acetaminophen -> Paracetamol")
check(tg[["Metformin HCl"]] == "Metformin", "alias/salt: Metformin HCl -> Metformin")
check(tg[["metformin hydrochloride"]] == "Metformin" && rl[["metformin hydrochloride"]] == "salt",
      "salt: metformin hydrochloride -> Metformin")
check(tg[["Paracetamol 500 mg film-coated tablets"]] == "Paracetamol", "ladder: strength/form stripped")
check(tg[["tacrolimus"]] == "Tacrolimus", "identity: ambiguous alias resolves to the bare INN")
check(tg[["Acetaminophen|Codeine"]] == "Codeine|Paracetamol", "combination snapped per component, re-sorted, in the registry spelling")
check(tg[["Dafalgan"]] == "Paracetamol", "brand alias -> INN")
check(tg[["AR101"]] == "Kbpa-101" && rl[["AR101"]] == "punct", "punctuation-only match")
check(is.na(tg[["Pembrolizumabb"]]), "no edit-distance snap (spelling slips go to C2)")
check(is.na(tg[["BNT162b1"]]), "BNT162b1 does not snap to BNT162b2 / Tozinameran")
check(is.na(tg[["Vincristin"]]) || tg[["Vincristin"]] != "Vinblastine", "vincristine never becomes vinblastine")
check(tg[["Carboplatin"]] == "Carboplatin", "carboplatin stays carboplatin")
check(is.na(tg[["Tacrolimus monohydrate"]]) || tg[["Tacrolimus monohydrate"]] == "Tacrolimus",
      "a salt never snaps to a different entity")
cl2 <- tibble(block_id = "b", cluster_no = 1:3, canonical = c("acetaminophen", "Totally new", "Paracetamol"),
              raw_substance = c("x1", "x2", "x3"))
s1 <- snap_to_registry(cl2, reg, file.path(V2, "registry_aliases.csv"), inn_path, verbose = FALSE)
s2 <- snap_to_registry(s1, reg, file.path(V2, "registry_aliases.csv"), inn_path, verbose = FALSE)
check(identical(s1$canonical, s2$canonical), "snap is idempotent")
check(s1$canonical[[3]] == "Paracetamol" && s1$canonical[[2]] == "Totally new",
      "exact names unchanged, new names kept")

cat("\n== L1: ref_index ==\n")
`%||%` <- function(a, b) if (!is.null(a)) a else b
script_fun(pp("helper_scripts", "substance_norm_pipeline_v2", "C_mint.R"), "apply_refs")
refs <- tibble(entity_id = c(e_par, e_met), label = c("Paracetamol", "Metformin"))
mk <- function(ri, canon) list(clusters = list(list(ref_index = ri, canonical = canon,
                                                    member_indices = list(1L, 2L),
                                                    substance_type = "small_molecule", confidence = 0.9)))
ans <- list(apply_refs(mk(1L, "paracetamol tablets"), refs), apply_refs(mk(1L, "x"), refs),
            apply_refs(mk(1L, "y"), refs), apply_refs(mk(0L, "Paracetamolum"), refs),
            apply_refs(mk(9L, "z"), refs))
check(ans[[1]]$clusters[[1]]$canonical == "Paracetamol", "ref_index becomes the exact registry name")
check(is.na(ans[[5]]$clusters[[1]]$canonical), "ref_index out of range is a no-vote")
check(apply_refs(mk(0L, "Paracetamolum  [14 trials]"), refs)$clusters[[1]]$canonical == "Paracetamolum",
      "an echoed '[14 trials]' is stripped from a minted name")
it <- tibble(key = "k", members = list(tibble(raw_substance = c("a", "b"))))
co <- consensus_clusters(ans, it, n_members = 2L, attrs = c("salt_form", "brand"),
                         type_field = "substance_type", fold = fold_name)
check(co$ok && co$value$clusters[[1]]$canonical == "Paracetamol" && co$agreement == 3L,
      "three ref votes + a free spelling -> the registry name at 3/5")

cat("\n== L3: adjudication apply ==\n")
mint <- tibble(cache_key = "k", block_id = "b", cluster_no = 1L,
               canonical = c("BNT162b1", "Paracalcitol", "Paracalcitol"),
               raw_substance = c("bnt 162 b1", "Paracalcitol 2mcg", "Metformin"),
               confidence = 0.5, reason = "m", model_id = "q", prompt_version = "v")
adj <- tibble(mint_cache_key = "k", raw_substance = c("bnt 162 b1", "Paracalcitol 2mcg", "Metformin"),
              canonical = c("BNT162b2", "Pembrolizumab", "Pembrolizumab"), confidence = "1", reason = "r")
ap <- suppressMessages(substance_adjudicate_apply(mint, adj))
check(ap$canonical[[1]] == "BNT162b1", "a choice with different code digits is refused")
check(ap$canonical[[2]] == "Pembrolizumab" && ap$cluster_no[[2]] >= 1000L, "a choice is applied")
b3 <- suppressMessages(registry_from_clusters(
  snap_to_registry(ap, reg, file.path(V2, "registry_aliases.csv"), inn_path, verbose = FALSE),
  reg, asg, raw_col = "raw_substance"))
check(b3$assignments$entity_id[b3$assignments$raw_substance == "Metformin"] == e_met,
      "an adjudicated cluster never re-points a registry row")
check(b3$assignments$entity_id[b3$assignments$raw_substance == "Paracalcitol 2mcg"] == e_pem,
      "a chosen reference name lands on the registry entity, not a new one")

cat("\n== retrieval: code names need their digits ==\n")
# The index drops numbers, so "MK-4830" used to retrieve every entity with an
# "MK-…" alias at score 1 (pilot 2026-12-07: 34 of 51 audit suspects).
al_codes <- file.path(tmp, "aliases_codes.csv")
write_csv(bind_rows(aliases, tibble(entity_id = c(e_pem, e_vbl), alias = c("mk-3475", "mk-0936"),
                                    alias_type = "chembl_synonym", source = "chembl")), al_codes)
ri_c <- substance_retrieval_index(reg, asg, al_codes)
hc <- function(q) substance_candidates(q, ri_c, k = 5L)$entity_id
check(length(hc("MK-4830")) == 0L, "a code name with other digits retrieves nothing (MK-4830)")
check(identical(hc("MK 3475")[1], e_pem), "a code name with the same digits still retrieves (MK 3475 -> Pembrolizumab)")
check(e_par %in% hc("Paracetamol 500 mg"), "a drug name with a strength is not treated as a code")

cat("\n== D merge guard: names a merge never crosses ==\n")
# Wrong merges from su-merge-pilot (2026-12-18), and right ones that must pass.
clash <- function(a, b) merge_name_clash(a, b)
check(identical(clash("Neisseria meningitidis group c polysaccharide conjugate",
                      "Neisseria meningitidis group a polysaccharide conjugate"), "letter"),
      "serogroup C never merges into serogroup A")
check(identical(clash("Influenza a virus hemagglutinin (H5N1)", "Influenza a virus hemagglutinin"), "code"),
      "an influenza subtype never merges into the generic antigen")
check(identical(clash("Pneumococcal polysaccharide serotype 19a", "Pneumococcal polysaccharide serotype 19f"), "code"),
      "serotype 19A never merges into 19F")
check(identical(clash("Bimatoprost grenod", "Bimatoprost"), "not_salt") &&
        identical(clash("Gemcitabine elaidate", "Gemcitabine"), "not_salt"),
      "a derivative with its own INN is not a salt of its parent")
ok_pairs <- list(c("Dexamethasone sodium phosphate", "Dexamethasone"),
                 c("Pemetrexed disodium hemipentahydrate", "Pemetrexed"),
                 c("Irinotecan anhydrous free-base", "Irinotecan"),
                 c("Methylprednisolone hemisuccinate", "Methylprednisolone"),
                 c("Recombinant human interferon alfa-2a", "Interferon alfa-2a"),
                 c("Olmesartan medoxomil", "Olmesartan"),
                 c("Hepatitis b virus hbsag surface protein antigen", "Hepatitis b surface antigen"),
                 c("Japanese-encephalitis virus, inactivated (attenuated)", "Japanese encephalitis virus, inactivated"),
                 c("Salmeterol|fluticasone propionate", "Fluticasone propionate|salmeterol xinafoate"),
                 c("Split influenza virus, inactivated, containing antigen: a/california/7/2009 (h1n1)v like strain",
                   "Influenza virus vaccine"))
check(all(vapply(ok_pairs, function(p) is.na(clash(p[[1]], p[[2]])), logical(1))),
      "salts, hydrates, ester prodrugs, form words, reorderings and strain-named influenza still merge")

cat("\n== check_priority.R / audit_synonyms.R ==\n")
reg_w <- reg |> filter(!entity_id %in% c(e_mod2, e_mod3))   # start without synonyms
registry_write(reg_w, file.path(V2, "registry.csv"))
assignments_write(asg |> filter(entity_id != e_mod2), file.path(V2, "assignments.csv"), "raw_substance")
write_csv(tibble(raw_substance = c("Fake 1", "brand new"), n_trials = 1L, reason = "x"),
          file.path(DATA, "substance_residue.csv"))
write_csv(tibble(raw_substance = "Not yet assigned", n_trials = 1L, reason = "junk"),
          file.path(DATA, "substance_rejected.csv"))
env <- c(paste0("SUBSTANCE_V2_DIR=", V2), paste0("DATA_DIR=", DATA))
cp <- function(...) suppressWarnings(system2("Rscript", c(pp("helper_scripts", "substance_norm_pipeline_v2",
                                                            "check_priority.R"), ...),
                                            env = env, stdout = TRUE, stderr = TRUE))
snapf <- file.path(tmp, "A_snapshot.csv")
cp(paste0("--snapshot=", snapf))
r <- cp(paste0("--against=", snapf))
check(is.null(attr(r, "status")), "check_priority passes on the untouched state")
violate <- function(label, f) {
  registry_write(reg_w, file.path(V2, "registry.csv"))
  assignments_write(asg |> filter(entity_id != e_mod2), file.path(V2, "assignments.csv"), "raw_substance")
  f()
  r <- cp(paste0("--against=", snapf))
  check(identical(attr(r, "status"), 1L), paste("check_priority fails on:", label))
}
violate("a registry row re-pointed", function() {
  a <- assignments_read(file.path(V2, "assignments.csv"), "raw_substance")
  a$entity_id[a$raw_substance == "Metformin"] <- e_mod; a$decided_by[a$raw_substance == "Metformin"] <- "model"
  assignments_write(a, file.path(V2, "assignments.csv"), "raw_substance")
})
violate("a human pin changed", function() {
  a <- assignments_read(file.path(V2, "assignments.csv"), "raw_substance")
  a$entity_id[a$raw_substance == "pinned thing"] <- e_car
  assignments_write(a, file.path(V2, "assignments.csv"), "raw_substance")
})
violate("a rejected string assigned", function() {
  a <- assignments_read(file.path(V2, "assignments.csv"), "raw_substance")
  a <- bind_rows(a, a[a$raw_substance == "Fake 1", ] |> mutate(raw_substance = "Not yet assigned"))
  assignments_write(a, file.path(V2, "assignments.csv"), "raw_substance")
})
violate("a model row outside the residue", function() {
  a <- assignments_read(file.path(V2, "assignments.csv"), "raw_substance")
  a <- bind_rows(a, a[a$raw_substance == "Fake 1", ] |> mutate(raw_substance = "never in residue"))
  assignments_write(a, file.path(V2, "assignments.csv"), "raw_substance")
})
violate("a registry entity merged into a model entity", function() {
  r <- registry_read(file.path(V2, "registry.csv"))
  r$merged_into[r$entity_id == e_met] <- e_mod
  registry_write(r, file.path(V2, "registry.csv"))
})
violate("a model entity that is a registry synonym", function() {
  registry_write(reg, file.path(V2, "registry.csv"))      # brings back model 'Acetaminophen'
})
au <- suppressWarnings(system2("Rscript", c(pp("helper_scripts", "substance_norm_pipeline_v2", "audit_synonyms.R"),
                                            "--no-retrieval"), env = env, stdout = TRUE, stderr = TRUE))
aud <- read_csv(file.path(V2, "audit_synonyms.csv"), show_col_types = FALSE)
check(any(aud$canonical == "Acetaminophen" & aud$class == "deterministic"),
      "audit_synonyms lists model 'Acetaminophen' as a deterministic synonym")

cat("\n== restore-human conflict report ==\n")
to <- file.path(tmp, "restore"); dir.create(to)
registry_write(reg, file.path(to, "registry.csv"))
assignments_write(asg, file.path(to, "assignments.csv"), "raw_substance")
write_csv(tibble(raw_substance = c("PARACETAMOL 500MG", "Metformin"), entity_id = NA,
                 confidence = 1, channel = "manual", reason = "r", decided_by = "human",
                 decided_at_utc = "t", model_id = "curation", prompt_version = "p",
                 canonical = c("Codeine", "metformin"), entity_type = NA, salt_form = NA,
                 brand = NA, note = NA),
          file.path(to, "human_pins.csv"))
system2("Rscript", c(pp("helper_scripts", "llm_norm", "hpc_fresh_state.R"), "--domain=substance",
                     "--restore-human", paste0("--to=", to)), env = env, stdout = TRUE, stderr = TRUE)
conf <- read_csv(file.path(to, "human_pin_conflicts.csv"), show_col_types = FALSE)
ra <- assignments_read(file.path(to, "assignments.csv"), "raw_substance")
check(nrow(conf) == 1L && conf$raw_substance == "PARACETAMOL 500MG",
      "a pin that contradicts a registry match is reported (a matching one is not)")
check(ra$entity_id[ra$raw_substance == "PARACETAMOL 500MG"] == e_cod &&
        ra$decided_by[ra$raw_substance == "PARACETAMOL 500MG"] == "human",
      "the human pin still wins")

cat("\n== Qwen pilot guards: one component, short-word clash ==\n")
pn <- paste0("Pneumococcal polysaccharide serotype ", c(1, 3, 4, 5, "6a", 8, "19a", "19f", "33f"), collapse = "|")
mmr <- "Measles virus enders edmonston strain (live, attenuated)|mumps virus jeryl lynn|rubella virus wistar ra 27/3"
check(names_one_component("PNEUMOCOCCAL POLYSACCHARIDE SEROTYPE 8", pn) &&
        names_one_component("PNEUMOCOCCAL POLYSACCHARIDE SEROTYPE 19A CONJUGATED TO CRM197", pn) &&
        names_one_component("Live attenuated measles virus Schwarz strain", mmr) &&
        names_one_component("vibostolimab", "Pembrolizumab|vibostolimab"),
      "a string naming one component is not the combination")
check(!names_one_component("Prevenar 13", pn) && !names_one_component("MK-7684A", "Pembrolizumab|vibostolimab") &&
        !names_one_component("measles, mumps and rubella vaccine", mmr) &&
        !names_one_component("Paracetamol", "Paracetamol"),
      "a brand, a code, or a string naming several components may be the combination")
nm <- c("Haemagglutinin from A", "Haemagglutinin from B", "Haemagglutinin from A")
check(length(unique(.merge_close_keys(fold_name(nm), names = nm))) == 2L &&
        length(unique(.merge_close_keys(fold_name(nm)))) == 1L,
      "with names, a one-letter WORD keeps two votes apart (sponsor rule unchanged without)")
nm <- c("Pembrolizumab", "Pembrolizumabb", "Bordetella pertussis sulphate", "Bordetella pertussis sulfate")
check(length(unique(.merge_close_keys(fold_name(nm), names = nm))) == 2L,
      "spelling slips in long words still join")
cr <- tibble(entity_id = "E_PCV", label = pn)
mem <- tibble(raw_substance = c("PNEUMOCOCCAL POLYSACCHARIDE SEROTYPE 8", "Prevenar 13"))
one <- function(ix) list(clusters = list(list(canonical = "x", ref_index = 1L, member_indices = as.list(ix))))
check(is.na(apply_refs(one(1:2), cr, mem)$clusters[[1]]$canonical) &&
        apply_refs(one(2L), cr, mem)$clusters[[1]]$canonical == pn &&
        apply_refs(one(1:2), cr)$clusters[[1]]$canonical == pn,
      "C_mint drops a combination name for a cluster holding a one-component string")
cat("\n== B_assign import: a match needs every run ==\n")
it <- tibble(cands = list(tibble(label = c("A", "B", "C"))))
ans <- function(ix) lapply(ix, function(i) list(chosen_index = i, confidence = 0.9, reason = "r"))
r5 <- assign_require_agreement(consensus_choice(ans(c(2, 2, 2, 2, 2)), it, lo = -1L), 5L)
r4 <- assign_require_agreement(consensus_choice(ans(c(2, 2, 2, 2, 1)), it, lo = -1L), 5L)
r3 <- assign_require_agreement(consensus_choice(ans(c(2, 2, 2, 1, 3)), it, lo = -1L), 5L)
rn <- assign_require_agreement(consensus_choice(ans(c(-1, -1, -1, -1, 2)), it, lo = -1L), 5L)
ra <- assign_require_agreement(consensus_choice(ans(c(0, 0, 0, 2, 2)), it, lo = -1L), 5L)
r4b <- assign_require_agreement(consensus_choice(ans(c(2, 2, 2, 2, 1)), it, lo = -1L), 4L)
check(r5$value$chosen_index == 2L, "5/5 match kept")
check(r4$value$chosen_index == 0L && r3$value$chosen_index == 0L &&
        grepl("^\\[below 5 agreeing runs: candidate 2 abstained\\] \\[4/5\\]", r4$value$reason),
      "4/5 and 3/5 matches become abstentions, the reason keeps the vote")
check(rn$value$chosen_index == -1L && ra$value$chosen_index == 0L,
      "not-a-substance and abstain answers keep the normal consensus rule")
check(r4b$value$chosen_index == 2L, "--min-agreement=4 keeps a 4/5 match")
unlink(tmp, recursive = TRUE)
cat(sprintf("\n%s (%d failure%s)\n", if (!length(failures)) "ALL CHECKS PASSED" else "CHECKS FAILED",
            length(failures), if (length(failures) == 1L) "" else "s"))
quit(save = "no", status = if (length(failures)) 1L else 0L)
