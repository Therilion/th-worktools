# Changelog

## [0.3.5](https://github.com/Therilion/th-worktools/compare/v0.3.4...v0.3.5) (2026-12-31)


### Features

* add uninstall.sh to remove kit symlinks ([#92](https://github.com/Therilion/th-worktools/issues/92)) ([3322e0c](https://github.com/Therilion/th-worktools/commit/3322e0c90c19232fc9d691095a52056968e8f183))


### Bug Fixes

* **th-pr-review:** verify citations and isolate security tests ([#87](https://github.com/Therilion/th-worktools/issues/87)) ([e6b6cbf](https://github.com/Therilion/th-worktools/commit/e6b6cbfc99bc423248bdac9aae2f128aa8fcd115))
* **th-worktree:** check local state before closing or creating ([#89](https://github.com/Therilion/th-worktools/issues/89)) ([fa64140](https://github.com/Therilion/th-worktools/commit/fa64140e63b9e0b367348eef1bdcb0064c7b0135))
* **th-worktree:** reject keep prefixes and flag missing worktrees ([#93](https://github.com/Therilion/th-worktools/issues/93)) ([8431bfd](https://github.com/Therilion/th-worktools/commit/8431bfd8566e9fd420fed85d1822a1e94974a06f))

## [0.3.4](https://github.com/Therilion/th-worktools/compare/v0.3.3...v0.3.4) (2026-12-24)


### Features

* **th-pr-review:** confirm major findings with a temporary test ([#82](https://github.com/Therilion/th-worktools/issues/82)) ([06fd0d2](https://github.com/Therilion/th-worktools/commit/06fd0d2a263b093e89eccb5a91f67361ec2444cf))
* **th-pr-review:** keep findings independent from earlier reviews ([#80](https://github.com/Therilion/th-worktools/issues/80)) ([ef01c87](https://github.com/Therilion/th-worktools/commit/ef01c876807861410a829edc3ebf11afba96fdba))
* **th-pr-review:** keep review comments general and consistent ([#83](https://github.com/Therilion/th-worktools/issues/83)) ([0fb78d6](https://github.com/Therilion/th-worktools/commit/0fb78d6599c1d73760abfdf9a7013bd902ce1049))
* **th-pr-review:** show untested areas in the report ([#81](https://github.com/Therilion/th-worktools/issues/81)) ([f396050](https://github.com/Therilion/th-worktools/commit/f396050ac4712b100859821d22c23d6f3cd8b827))
* **th-pr-review:** trace data beyond the diff and require evidence ([#79](https://github.com/Therilion/th-worktools/issues/79)) ([ee27c68](https://github.com/Therilion/th-worktools/commit/ee27c68439a8261c546569c84ff7f491b08c8243))


### Bug Fixes

* **th-pr-review:** stop reports from overstating their evidence ([#85](https://github.com/Therilion/th-worktools/issues/85)) ([bfb6cac](https://github.com/Therilion/th-worktools/commit/bfb6cac8be2319a809a06b82af45dffe03994a5a))

## [0.3.3](https://github.com/Therilion/th-worktools/compare/v0.3.2...v0.3.3) (2026-12-22)


### Features

* **th-pr-review:** check real input formats on security changes ([#77](https://github.com/Therilion/th-worktools/issues/77)) ([1b224b9](https://github.com/Therilion/th-worktools/commit/1b224b9c98ee45edc3fdee1bca7f0d2122d99704))
* **th-pr-review:** run a configured test command without a lockfile ([#75](https://github.com/Therilion/th-worktools/issues/75)) ([57446ec](https://github.com/Therilion/th-worktools/commit/57446ec02e51904a195c83424581516285b43027))
* **th-pr-review:** skip install when dependencies did not change ([#78](https://github.com/Therilion/th-worktools/issues/78)) ([1dc4289](https://github.com/Therilion/th-worktools/commit/1dc42890d5e8edf0e0a35a304a43bdc7a1b0b263))

## [0.3.2](https://github.com/Therilion/th-worktools/compare/v0.3.1...v0.3.2) (2026-12-21)


### Features

* **th-pr-review:** add --projects to test ([#74](https://github.com/Therilion/th-worktools/issues/74)) ([1470590](https://github.com/Therilion/th-worktools/commit/1470590e351f588a94b1cd04203dfd3a2512ffbc))
* **th-pr-review:** read linked GitHub issues and trim Jira output ([#71](https://github.com/Therilion/th-worktools/issues/71)) ([5fba0b4](https://github.com/Therilion/th-worktools/commit/5fba0b4fc78816d6f2ec2f9d19ed7c0849a3bbaf))
* **th-pr-review:** report test results per Nx project ([#73](https://github.com/Therilion/th-worktools/issues/73)) ([86cd5bf](https://github.com/Therilion/th-worktools/commit/86cd5bf1689497cc1265442adb1c3937956479b5))
* **th-pr-review:** report whether the PR diff changed in start ([#69](https://github.com/Therilion/th-worktools/issues/69)) ([dca8777](https://github.com/Therilion/th-worktools/commit/dca8777b51ccd39cf8fca981e19a7d99da47d346))
* update PR worktrees in place for re-reviews ([#67](https://github.com/Therilion/th-worktools/issues/67)) ([2b25ef8](https://github.com/Therilion/th-worktools/commit/2b25ef88f82486c785492a0ba332a3de5003cafd))


### Bug Fixes

* mask credentials in unsupported origin URL errors ([#70](https://github.com/Therilion/th-worktools/issues/70)) ([d713ae3](https://github.com/Therilion/th-worktools/commit/d713ae370c3cbb5abfdd7581bf9361ef02a7ad4a))
* **th-pr-review:** explain GitHub review rejections in publish ([#72](https://github.com/Therilion/th-worktools/issues/72)) ([64d0fa1](https://github.com/Therilion/th-worktools/commit/64d0fa1f35f9f8f68a164d9cd52265d9928a7630))

## [0.3.1](https://github.com/Therilion/th-worktools/compare/v0.3.0...v0.3.1) (2026-12-16)


### Features

* **th-pr-review:** add --timeout to test and mutate ([#64](https://github.com/Therilion/th-worktools/issues/64)) ([0cba3c8](https://github.com/Therilion/th-worktools/commit/0cba3c84e5fea8e771a11fa0afc7b5860aba86d6))
* **th-pr-review:** run typecheck and lint with nx affected ([#65](https://github.com/Therilion/th-worktools/issues/65)) ([0b3981e](https://github.com/Therilion/th-worktools/commit/0b3981ef32d00877c3570ff97037302aaf6dd823))
* **th-repo-context:** search the ticket key in the repo history ([#61](https://github.com/Therilion/th-worktools/issues/61)) ([991ff2d](https://github.com/Therilion/th-worktools/commit/991ff2df45f94cb33e1d797736bb9e3629b604cb))
* **th-repo-context:** skip agent config dirs and use description as summary ([#62](https://github.com/Therilion/th-worktools/issues/62)) ([7a6a3a7](https://github.com/Therilion/th-worktools/commit/7a6a3a7708ad310ee5324fd1cd10de6a55d385dd))


### Bug Fixes

* print only the usage line on usage errors ([#59](https://github.com/Therilion/th-worktools/issues/59)) ([e5dea5c](https://github.com/Therilion/th-worktools/commit/e5dea5c70f726945f64c89d37ba4b6d80342b157))
* **th-pr-review:** keep the stryker config filter under --timeout ([#66](https://github.com/Therilion/th-worktools/issues/66)) ([7340371](https://github.com/Therilion/th-worktools/commit/73403718bf014170e7eadf99d6e2573bf4115783))
* **th-pr-review:** mark restore --json dry-run with to_restore ([#58](https://github.com/Therilion/th-worktools/issues/58)) ([08257d2](https://github.com/Therilion/th-worktools/commit/08257d2fd83a6ea30a0385f0b5be9eef490af041))
* **th-worktree:** reject link origins in the git dir or the worktrees root ([#60](https://github.com/Therilion/th-worktools/issues/60)) ([58c588d](https://github.com/Therilion/th-worktools/commit/58c588d37e343b01c33c7430f1feae4af2a0a6a7))
* **th-worktree:** show locked worktrees and use the full default ref ([#57](https://github.com/Therilion/th-worktools/issues/57)) ([07dda6e](https://github.com/Therilion/th-worktools/commit/07dda6e85089514efb78687f49f0c1f21ae8c810))

## [0.3.0](https://github.com/Therilion/th-worktools/compare/v0.2.2...v0.3.0) (2026-12-15)


### Features

* **th-pr-review:** add th-review draft and publish ([#48](https://github.com/Therilion/th-worktools/issues/48)) ([5409b1e](https://github.com/Therilion/th-worktools/commit/5409b1e4c80435f49e41c35275aaca3f30162633))
* **th-pr-review:** add th-review mutate and restore ([#51](https://github.com/Therilion/th-worktools/issues/51)) ([06d1917](https://github.com/Therilion/th-worktools/commit/06d191797c8bacc46c9bec18bb0a72ce276d2bc8))
* **th-pr-review:** add th-review start for re-reviews ([#55](https://github.com/Therilion/th-worktools/issues/55)) ([e532d24](https://github.com/Therilion/th-worktools/commit/e532d24bcf658e738881ede8c95249127e5ff41a))
* **th-pr-review:** add th-review test with summarized results ([#50](https://github.com/Therilion/th-worktools/issues/50)) ([0651a30](https://github.com/Therilion/th-worktools/commit/0651a306e125a265accfdcf2fbbd6585910567a3))
* **th-pr-review:** find Stryker configs per project in mutate ([#52](https://github.com/Therilion/th-worktools/issues/52)) ([3ddf85b](https://github.com/Therilion/th-worktools/commit/3ddf85b4b274ee6860a9d3021ce7cbe0c7899914))
* **th-repo-context:** add --ticket to th-ctx and Jira to th-pr-review ([#54](https://github.com/Therilion/th-worktools/issues/54)) ([fdf576a](https://github.com/Therilion/th-worktools/commit/fdf576a59182001a35f74dc1914edffab28f826e))
* **th-repo-context:** index docs dirs declared in ctx.conf ([#53](https://github.com/Therilion/th-worktools/issues/53)) ([b04e6e2](https://github.com/Therilion/th-worktools/commit/b04e6e225da37a61868c15d9d5f8d269a14f38d4))


### Bug Fixes

* **th-pr-review:** keep the recorded base in draft without --base ([#56](https://github.com/Therilion/th-worktools/issues/56)) ([f8cab9e](https://github.com/Therilion/th-worktools/commit/f8cab9e737165579f328d2eb685bc7d6e835b00a))

## [0.2.2](https://github.com/Therilion/th-worktools/compare/v0.2.1...v0.2.2) (2026-12-08)


### Bug Fixes

* **th-worktree:** check local worktrees before --remote network access ([#45](https://github.com/Therilion/th-worktools/issues/45)) ([fef75e5](https://github.com/Therilion/th-worktools/commit/fef75e5fafcf427fa78836314ca2736a2d9e1f4a))

## [0.2.1](https://github.com/Therilion/th-worktools/compare/v0.2.0...v0.2.1) (2026-12-08)


### Bug Fixes

* **th-worktree:** keep in-use branches and fail on worktree list errors ([#43](https://github.com/Therilion/th-worktools/issues/43)) ([841a1fd](https://github.com/Therilion/th-worktools/commit/841a1fdf9e6d74a83c19e63e1b884b437c26c752))
* **th-worktree:** reject .conf links whose origin escapes the repo ([#42](https://github.com/Therilion/th-worktools/issues/42)) ([16fa470](https://github.com/Therilion/th-worktools/commit/16fa470b45716c5bab98d8b7051c0a97e7ee855c))

## [0.2.0](https://github.com/Therilion/th-worktools/compare/v0.1.3...v0.2.0) (2026-12-07)


### Features

* **th-repo-context:** add --budget and grouping to th-ctx index ([#40](https://github.com/Therilion/th-worktools/issues/40)) ([5cbad6f](https://github.com/Therilion/th-worktools/commit/5cbad6fda3fd8258989dd760a00bb8d3f6a5e9bd))
* **th-repo-context:** add --changed to th-ctx index ([#41](https://github.com/Therilion/th-worktools/issues/41)) ([f55eea8](https://github.com/Therilion/th-worktools/commit/f55eea8f5f24323203a67c8e8ee572ce85fcbb97))
* **th-repo-context:** add th-ctx index ([#38](https://github.com/Therilion/th-worktools/issues/38)) ([230b595](https://github.com/Therilion/th-worktools/commit/230b595bbfc267060856ee36fefa6bd8301110f3))

## [0.1.3](https://github.com/Therilion/th-worktools/compare/v0.1.2...v0.1.3) (2026-11-14)


### Features

* **th-worktree:** add an org-level .conf with optional link? entries ([#35](https://github.com/Therilion/th-worktools/issues/35)) ([15aaedb](https://github.com/Therilion/th-worktools/commit/15aaedb5d58769d3e4cfaabac6e77c017e0043ec))
* **th-worktree:** add th-wt link to re-apply the repo .conf ([#32](https://github.com/Therilion/th-worktools/issues/32)) ([1479dfc](https://github.com/Therilion/th-worktools/commit/1479dfcd2df9e477af0451491152f17edc8b1d2d))
* **th-worktree:** keep long-lived branches declared in the repo .conf ([#33](https://github.com/Therilion/th-worktools/issues/33)) ([799666d](https://github.com/Therilion/th-worktools/commit/799666d2cb384de9993071b4b3b3ac718b952fe4))

## [0.1.2](https://github.com/Therilion/th-worktools/compare/v0.1.1...v0.1.2) (2026-11-14)


### Features

* **th-worktree:** close a worktree by path, also with a detached HEAD ([#29](https://github.com/Therilion/th-worktools/issues/29)) ([c87ab1d](https://github.com/Therilion/th-worktools/commit/c87ab1d6c1226c4420937f056698e172f151759f))


### Bug Fixes

* **th-worktree:** validate the repo .conf before creating the worktree ([#30](https://github.com/Therilion/th-worktools/issues/30)) ([21b2e5c](https://github.com/Therilion/th-worktools/commit/21b2e5c76f632876617be1f5f6fc3f3e85089328))

## [0.1.1](https://github.com/Therilion/th-worktools/compare/v0.1.0...v0.1.1) (2026-11-14)


### Features

* **th-worktree:** add deps-prefix to the repo .conf ([#28](https://github.com/Therilion/th-worktools/issues/28)) ([749a4ec](https://github.com/Therilion/th-worktools/commit/749a4eccd4576ac1e18c6f3ab8df4f9feac5b5b0))
* **th-wt:** show progress and a summary when creating worktrees ([#24](https://github.com/Therilion/th-worktools/issues/24)) ([d91b674](https://github.com/Therilion/th-worktools/commit/d91b6743e0d6ee7b62591d546965669297443816))


### Bug Fixes

* **list:** exit 1 with a message when git worktree list fails ([#26](https://github.com/Therilion/th-worktools/issues/26)) ([2f8e0d6](https://github.com/Therilion/th-worktools/commit/2f8e0d60a7ec93648ed9780cb7c198d3d488caba))
* **th-worktree:** never wait for ssh passphrases or askpass in th-wt ([#27](https://github.com/Therilion/th-worktools/issues/27)) ([c324cf7](https://github.com/Therilion/th-worktools/commit/c324cf7408d5cd79cdd66131799d3a46f2f2adea))

## 0.1.0 (2026-11-13)


### Features

* **config:** configure PR limit via TH_PR_LIMIT for list --remote ([#16](https://github.com/Therilion/th-worktools/issues/16)) ([a2b27c8](https://github.com/Therilion/th-worktools/commit/a2b27c859095b11ec51027eec4f7842524437c2c))
* **install:** install the kit choosing agents ([#18](https://github.com/Therilion/th-worktools/issues/18)) ([4c62a01](https://github.com/Therilion/th-worktools/commit/4c62a01b2ebe537e3c23a0d594c662bbd45d35e1))
* **release:** version the kit with release-please ([#21](https://github.com/Therilion/th-worktools/issues/21)) ([7c9dc0b](https://github.com/Therilion/th-worktools/commit/7c9dc0b409c96f2aa1d6fed3daab1b516ea624c9))
* **th-worktree:** abort with exit 3 if git or jq is missing ([c763357](https://github.com/Therilion/th-worktools/commit/c763357c6fbe28206c7d923f8bc2248ca32a2632))
* **th-worktree:** abort with exit 4 if the branch exists ([aa54664](https://github.com/Therilion/th-worktools/commit/aa5466491d7d85b22fd201948bdf915de962ffbe))
* **th-worktree:** abort with exit 4 if the destination exists ([07bfe15](https://github.com/Therilion/th-worktools/commit/07bfe15533e9d4079e11a41212d77d9ad4f70dd6))
* **th-worktree:** abort with exit 4 if there is no origin ([de968ee](https://github.com/Therilion/th-worktools/commit/de968ee8fea3252a33ea656f649afc775243ca46))
* **th-worktree:** accept --remote in checkout, keeping local branches as is ([b5d0851](https://github.com/Therilion/th-worktools/commit/b5d0851bfd3338e823fdb6321b86ea47880079d2))
* **th-worktree:** add --base to new ([696bc9e](https://github.com/Therilion/th-worktools/commit/696bc9e5dfd83e529d0127ac25f6e33badaee00f))
* **th-worktree:** add --json output to list ([c6f0717](https://github.com/Therilion/th-worktools/commit/c6f07171c9b03212a96d8aa08a467d13f4474c35))
* **th-worktree:** add --json output to new ([0b12246](https://github.com/Therilion/th-worktools/commit/0b12246153cdb9560db6c7d7b022845373f8f464))
* **th-worktree:** add --json to checkout ([ea8f6bc](https://github.com/Therilion/th-worktools/commit/ea8f6bc7aa52fb84144faac71fb34fc1e8c91f57))
* **th-worktree:** add checkout for an existing local branch ([23ed522](https://github.com/Therilion/th-worktools/commit/23ed522e980c2b8a217be7b169b5034ace85dee9))
* **th-worktree:** add close dry-run with plan and --json ([35c4677](https://github.com/Therilion/th-worktools/commit/35c467750055f61f67c760be08cfce1bfafc760c))
* **th-worktree:** add list subcommand skeleton ([5694fc5](https://github.com/Therilion/th-worktools/commit/5694fc58036cfb3d7f4ec2c8285731d993fe97ca))
* **th-worktree:** add SKILL.md and skill lint ([a128b30](https://github.com/Therilion/th-worktools/commit/a128b30b80ba5625c534aa0a59d85c6f6a248002))
* **th-worktree:** block close on unsaved work unless --force ([7743fd5](https://github.com/Therilion/th-worktools/commit/7743fd5cb050c99f2abb7f8ca869c67afabe53f8))
* **th-worktree:** branch new worktrees from origin's default branch ([79d7542](https://github.com/Therilion/th-worktools/commit/79d754201fd32040fc1e20aba402c3e13d9614c2))
* **th-worktree:** checkout a branch that only exists on origin with --remote ([d8129b2](https://github.com/Therilion/th-worktools/commit/d8129b28f75968c970c864678fc0f8336195fd4f))
* **th-worktree:** checkout an already fetched origin branch offline ([459cee9](https://github.com/Therilion/th-worktools/commit/459cee9dfbc6f51ebc15c8fdeefbd3096f9632ea))
* **th-worktree:** checkout an existing local or origin branch ([94d7367](https://github.com/Therilion/th-worktools/commit/94d7367c54ab47126dc40cd310d7fa0e16282e56))
* **th-worktree:** close --remote with the GitHub PR state ([b308397](https://github.com/Therilion/th-worktools/commit/b308397f105f05705a62b06f14ea04ac18ec343b))
* **th-worktree:** close --remote with the GitHub PR state ([20ec2aa](https://github.com/Therilion/th-worktools/commit/20ec2aaafaaf1f7d730c33d960426683df17969d))
* **th-worktree:** close a worktree with dry-run and confirmation ([54d6a3a](https://github.com/Therilion/th-worktools/commit/54d6a3a28a3554cad14efa3a2083becdbafd045c))
* **th-worktree:** close clean worktrees with --yes ([2a4a7fb](https://github.com/Therilion/th-worktools/commit/2a4a7fbdcf7cadf8a4f8c46dbc3ed734ca1793c5))
* **th-worktree:** configure root and deps install via config or env ([#13](https://github.com/Therilion/th-worktools/issues/13)) ([2e75907](https://github.com/Therilion/th-worktools/commit/2e75907ba34b7df5871cdaaa6cf0ffce16b6e308))
* **th-worktree:** create a worktree for a new branch ([3edc56b](https://github.com/Therilion/th-worktools/commit/3edc56b293a5b5a8c44878707efb0d0c3b5c1bd4))
* **th-worktree:** derive owner/repo from https remotes ([879a896](https://github.com/Therilion/th-worktools/commit/879a8967cfe10ad49249c24aa4af898f06cea1e2))
* **th-worktree:** exit 2 on an invalid checkout branch name ([db2a0c0](https://github.com/Therilion/th-worktools/commit/db2a0c01d30f972d658ed3339f644a6ba6decc83))
* **th-worktree:** exit 4 when checkout --remote cannot read origin ([058f68f](https://github.com/Therilion/th-worktools/commit/058f68fd11fbda4817eff3a46a3cf1d1e2db58dd))
* **th-worktree:** exit 4 when checkout finds the branch nowhere ([1ec3942](https://github.com/Therilion/th-worktools/commit/1ec39421e6b722e49d27b83e486ffc7c55fd08e4))
* **th-worktree:** exit 4 when the branch is checked out in another worktree ([fd1417f](https://github.com/Therilion/th-worktools/commit/fd1417f823b55a72d0639b613f5fe2f009b3a528))
* **th-worktree:** exit 4 when the checkout destination exists ([1f773d1](https://github.com/Therilion/th-worktools/commit/1f773d1a668b8e44e117b278a20fef5931375991))
* **th-worktree:** fail with clear errors when list --remote cannot reach gh or origin ([5e2e060](https://github.com/Therilion/th-worktools/commit/5e2e0609f595402e8608ff9665d514120bfaea78))
* **th-worktree:** flag PRs with local commits after their head in list --remote ([4699b74](https://github.com/Therilion/th-worktools/commit/4699b742f2760f7720a316b02e59eb040822d059))
* **th-worktree:** handle missing origin/HEAD and bad args in list ([c5427ea](https://github.com/Therilion/th-worktools/commit/c5427ea831df9ec23a0f5e71aa4ace330fb3fdac))
* **th-worktree:** index worktrees with codegraph on create and close ([#14](https://github.com/Therilion/th-worktools/issues/14)) ([9bd80ba](https://github.com/Therilion/th-worktools/commit/9bd80ba17db5e5dc59bdd6268ae491b3b7b3064b))
* **th-worktree:** install dependencies when creating a worktree ([#10](https://github.com/Therilion/th-worktools/issues/10)) ([25d8ffa](https://github.com/Therilion/th-worktools/commit/25d8ffae6da8bbb1e398d987f38dc1ec74783ea8))
* **th-worktree:** link ignored files from the per-repo .conf ([#12](https://github.com/Therilion/th-worktools/issues/12)) ([b0598b2](https://github.com/Therilion/th-worktools/commit/b0598b28c31a25d5db90361801ef7bb719dd5f4c))
* **th-worktree:** list flags worktrees with tracked changes ([b57b8a5](https://github.com/Therilion/th-worktools/commit/b57b8a58b91aa54243228ace30a60698bcb12e39))
* **th-worktree:** list marks worktrees whose directory is gone ([e65853c](https://github.com/Therilion/th-worktools/commit/e65853cd189f159eaeff25f97a21423978e9e308))
* **th-worktree:** list only shows worktrees under the repo root ([bb3c3d0](https://github.com/Therilion/th-worktools/commit/bb3c3d063f3737fa6f947949415129d080bc7531))
* **th-worktree:** list reports branch containment ([c63decb](https://github.com/Therilion/th-worktools/commit/c63decb1c677606b086e0975f21a4a026bf4a7e1))
* **th-worktree:** list reports when there are no worktrees ([fbb957e](https://github.com/Therilion/th-worktools/commit/fbb957e906daf13bc032e14029d46465203ca048))
* **th-worktree:** list worktrees with local status (backlog [#2](https://github.com/Therilion/th-worktools/issues/2)a) ([5d451d6](https://github.com/Therilion/th-worktools/commit/5d451d6806c315814a4e9b2ed533e9f5fe1717b0))
* **th-worktree:** match the most recent PR per non-contained branch in list --remote ([eaa7a9f](https://github.com/Therilion/th-worktools/commit/eaa7a9f5b55892d1fdf7dc73acab87bd5513c16e))
* **th-worktree:** open a PR in its own worktree ([#9](https://github.com/Therilion/th-worktools/issues/9)) ([b8caa64](https://github.com/Therilion/th-worktools/commit/b8caa640db2ab12776bfd3f17b71072b9a2fd500))
* **th-worktree:** refresh origin's default branch in list --remote ([103cdfc](https://github.com/Therilion/th-worktools/commit/103cdfc771279ab83107994bba08f0b480ca55d8))
* **th-worktree:** show PR state in list --remote (backlog [#2](https://github.com/Therilion/th-worktools/issues/2)b, first slice) ([c530939](https://github.com/Therilion/th-worktools/commit/c5309399dd43567e3632517c61a6a942aff33bd1))
* **th-worktree:** subcommand --help and usage errors naming the argument ([d6803e6](https://github.com/Therilion/th-worktools/commit/d6803e6e8857b0da85750ca56e08540946efa847))
* **th-worktree:** subcommand --help and usage errors naming the argument ([7807856](https://github.com/Therilion/th-worktools/commit/78078566cbf8d87421f10df88012b885a63cef26))
* **th-worktree:** support Antigravity CLI ([#15](https://github.com/Therilion/th-worktools/issues/15)) ([8bd3fd1](https://github.com/Therilion/th-worktools/commit/8bd3fd1a47fe5c4198031a96e89f29c323e0bd71))
* **th-worktree:** validate usage and exit 2 on bad input ([610453d](https://github.com/Therilion/th-worktools/commit/610453dce291618380fe713deebc1e0854abfaf0))
* **th-worktree:** warn when list --remote may have missed older PRs ([3da0787](https://github.com/Therilion/th-worktools/commit/3da07874020bfbd950333dff71df1198df66061a))
* **th-wt:** use th-wt from the terminal ([#17](https://github.com/Therilion/th-worktools/issues/17)) ([67d69fa](https://github.com/Therilion/th-worktools/commit/67d69faa710eb216545392df79708af4f3f6b88f))
* **verify:** check the kit installation per agent ([#19](https://github.com/Therilion/th-worktools/issues/19)) ([d0ebeaa](https://github.com/Therilion/th-worktools/commit/d0ebeaa81465b9a56009fcc814e0f43b32f81133))


### Bug Fixes

* **tests:** abort when mktemp fails instead of using the cwd ([b8c84af](https://github.com/Therilion/th-worktools/commit/b8c84af8e490c1989f158f3fe306f1a9952a9c5d))
* **th-worktree:** accurate close plan for unreadable or shared worktrees ([3cadb94](https://github.com/Therilion/th-worktools/commit/3cadb944d238daaa80fe16f94188f4dc0814af18))
* **th-worktree:** avoid taking index locks when listing ([e9c9653](https://github.com/Therilion/th-worktools/commit/e9c9653f07508e711a400cd93601a27fe192e001))
* **th-worktree:** count untracked files as dirty regardless of git config ([d8cdb1a](https://github.com/Therilion/th-worktools/commit/d8cdb1a648b918d17f81451f3e18e931392585a9))
* **th-worktree:** create the branch without an upstream ([780d926](https://github.com/Therilion/th-worktools/commit/780d926bf86d930bc50a5c122e4864ae173d71be))
* **th-worktree:** disable git terminal prompts in th-wt ([1f8a9c8](https://github.com/Therilion/th-worktools/commit/1f8a9c88c8576a782b885eb644e16b8cd2af56a5))
* **th-worktree:** disable git terminal prompts in th-wt ([990d0fa](https://github.com/Therilion/th-worktools/commit/990d0fabaf78ac8ffcdf0e721717c79b0bb903a5))
* **th-worktree:** do not fetch tags in list --remote ([8bd25c6](https://github.com/Therilion/th-worktools/commit/8bd25c66bc96022e911064eaa77e9287c601485b))
* **th-worktree:** do not fetch tags in new ([3e2f497](https://github.com/Therilion/th-worktools/commit/3e2f49749b68b833a591e3980daa7e8c7775d01b))
* **th-worktree:** do not prune other worktrees in close ([88f2c16](https://github.com/Therilion/th-worktools/commit/88f2c16c449cc1e8f701c817fe9df79eba07037b))
* **th-worktree:** drop the branch when new cannot create the worktree ([#11](https://github.com/Therilion/th-worktools/issues/11)) ([4c18186](https://github.com/Therilion/th-worktools/commit/4c181862791201d0180911a188fa0632cf1f6347))
* **th-worktree:** drop the new branch when checkout cannot add the worktree ([7b68174](https://github.com/Therilion/th-worktools/commit/7b681744ecc166f204e7682b02686a09a0c34b19))
* **th-worktree:** exact ignored names, branch config and kept reasons ([064a54a](https://github.com/Therilion/th-worktools/commit/064a54ab5a84b90d24f5fea655c1c972dded443f))
* **th-worktree:** exit 1 with a message when git worktree add fails ([cfdbcae](https://github.com/Therilion/th-worktools/commit/cfdbcae5a83cf57e555759698113296258f289e9))
* **th-worktree:** exit 1 with a message when origin is unreadable ([2c88b6d](https://github.com/Therilion/th-worktools/commit/2c88b6d07f56364d57aeb047694dbff520761b4a))
* **th-worktree:** exit 4 when git cannot remove the worktree ([d0a61bb](https://github.com/Therilion/th-worktools/commit/d0a61bba1a9464a9a47bed88d2aa09b0094e4c88))
* **th-worktree:** exit 4 when new cannot read origin ([43624cd](https://github.com/Therilion/th-worktools/commit/43624cd361cfbf69c29029f84ac0d5d7fc4cf978))
* **th-worktree:** exit 4 when new cannot read origin ([9eaefd6](https://github.com/Therilion/th-worktools/commit/9eaefd68c949a9f62b47712d8accf721f13b1964))
* **th-worktree:** exit 4 when the base branch is not on origin ([23077c8](https://github.com/Therilion/th-worktools/commit/23077c860b973b397dedf9f818a805d3393d8bb8))
* **th-worktree:** fail when gh pr list does not return a JSON array ([97437c1](https://github.com/Therilion/th-worktools/commit/97437c1fbe62ff61bd0e5bb374eb763339c7376a))
* **th-worktree:** fetch the base explicitly and guard the fetch ([71d1fa3](https://github.com/Therilion/th-worktools/commit/71d1fa3522911a5191bd0be807debb2aa52c1fe5))
* **th-worktree:** ignore fork PRs when matching branches in list --remote ([a550688](https://github.com/Therilion/th-worktools/commit/a5506881682ec94e32ad1c0bfcdc01aff158bcc7))
* **th-worktree:** keep origin's default branch when closing its worktree ([7c7fe53](https://github.com/Therilion/th-worktools/commit/7c7fe534911e2cc940fe774f46d6356e86a4d414))
* **th-worktree:** list shows worktrees with a detached HEAD ([02bc73a](https://github.com/Therilion/th-worktools/commit/02bc73a4ef7662086db15e3117b3db1a7763fb0e))
* **th-worktree:** query gh with the origin's host in list --remote ([85418d3](https://github.com/Therilion/th-worktools/commit/85418d3dae40e3bf8ce120a2332591c4c2d4bd97))
* **th-worktree:** read the branch oid before checking it in close ([2b314b5](https://github.com/Therilion/th-worktools/commit/2b314b59b01cfebc5ed249e9f0592f7052cc15a8))
* **th-worktree:** read worktree list before matching to avoid SIGPIPE ([74a5fe2](https://github.com/Therilion/th-worktools/commit/74a5fe2a5f743c7efe986ff3096b55cc194a6796))
* **th-worktree:** reject --base values that are not branch names ([225f6a1](https://github.com/Therilion/th-worktools/commit/225f6a1131ef08e93c8e162339d4551cc63768e3))
* **th-worktree:** reject a branch named HEAD with exit 2 ([364585a](https://github.com/Therilion/th-worktools/commit/364585a6dddbdc34e74eb08a4b2ba9b255a5957e))
* **th-worktree:** reject an empty --base ([bebd47f](https://github.com/Therilion/th-worktools/commit/bebd47f63bd0cea48759d8a11b97a3f88e3ff9f7))
* **th-worktree:** reject invalid branch names before touching origin ([f1f3591](https://github.com/Therilion/th-worktools/commit/f1f3591a162f23e3a17e9849f2ce54c0dd0f93ec))
* **th-worktree:** reject origin URLs that yield an unsafe owner/repo ([5355052](https://github.com/Therilion/th-worktools/commit/5355052c063106084e6434932a65bc059b12ada3))
* **th-worktree:** report a branch that moved during close as kept ([2f1b61f](https://github.com/Therilion/th-worktools/commit/2f1b61ff47e86563a991246a150bf71de0c5689a))
* **th-worktree:** report a missing git repository instead of a missing origin ([7235300](https://github.com/Therilion/th-worktools/commit/7235300be5afd1a3d653498c6f1e2219ad39117e))
* **th-worktree:** report unknown ahead when the PR has no head commit ([519911b](https://github.com/Therilion/th-worktools/commit/519911baeb4fb03a97d78c4f40e611078a8471ac))
* **th-worktree:** report unknown containment when merge-base cannot decide ([10bc747](https://github.com/Therilion/th-worktools/commit/10bc747c2bb030b5bfa24fe32be3e3beebf0f71f))
* **th-worktree:** report unknown dirty state for missing worktrees ([c74c6a8](https://github.com/Therilion/th-worktools/commit/c74c6a847b0ebc6e6e1d0759947e6889f80e3f88))
* **th-worktree:** report unknown dirty state when git status fails ([c3468ab](https://github.com/Therilion/th-worktools/commit/c3468abce203b99b969c1a236c57c59703787b7f))
* **th-worktree:** report unknown status in close like list ([1922a2e](https://github.com/Therilion/th-worktools/commit/1922a2ed2202416daf3bd70191c4b054b9e898b7))
* **th-worktree:** require every gh pr list element to be an object ([f16f9b7](https://github.com/Therilion/th-worktools/commit/f16f9b74f56406d0ef3cda23eee796052c47cdc7))
* **th-worktree:** show ignored file names in close without quoting ([259a054](https://github.com/Therilion/th-worktools/commit/259a0546c9ab75fa5c39df3084a78bb74bdbbf94))
* **th-worktree:** show ignored files that close deletes ([2c9eecf](https://github.com/Therilion/th-worktools/commit/2c9eecf4be2a84859d6b29979968eed26595ed02))
* **th-worktree:** start worktrees from the full origin ref, not origin/&lt;name&gt; ([91cb146](https://github.com/Therilion/th-worktools/commit/91cb146be315b69e8934e19f6f88eb77880dc066))
* **th-worktree:** stop deriving a gh host from the origin URL ([5aeb886](https://github.com/Therilion/th-worktools/commit/5aeb88616330ff367464f2a86fe64d819c80eb8b))
* **th-worktree:** stop writing origin/HEAD in list --remote ([568aa4a](https://github.com/Therilion/th-worktools/commit/568aa4a9c20ed1ac882718103e14ab4804dd2d70))
* **th-worktree:** treat a dangling origin/HEAD as unknown containment ([64d7e3c](https://github.com/Therilion/th-worktools/commit/64d7e3ceb87764b97f40ed36081cfbcaa84bd775))
* **th-worktree:** use the full script path in SKILL.md and cover other exit codes ([13acf34](https://github.com/Therilion/th-worktools/commit/13acf34bc4e83a14be0d3f879a2e38e68f0c9e23))
