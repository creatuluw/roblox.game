# round-09 critic drive plan (session-owned fresh playtest, started via start_stop_play)
- boot captured at drive start; QA driven ONLY from Client datamodel via ReplicatedStorage.Remotes.QACommand:InvokeServer
- capture hygiene enforced before EVERY world shot: back-fire until open panel=nil -> scrim probe -> Camera.spec -> capture -> md5
