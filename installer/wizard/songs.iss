// Three free songs with the checksums of their files, from a fixed state of the collection
function LoadFreeSongs(const Songs: String): Boolean;
begin
  Result := True;
  if not LoadSong(Songs, 'Jonathan Coulton - The Future Soon', 'audio.mp3=c860d6c41624273626873b6ff460ce64e0711f8289db248f0cf00a128f0e8912 background.jpg=8098b3d78822264dfe11d21430c732e98d7a91412b65c542ae4e7447308181d0 cover.jpg=85c6a6872e4ce7294d1c52b43c3e8d8f689eca2cc2341605d7009306b671e7d8 license.txt=8a74a1cb8e583b01ec0e69af698e0b2f32d9cce02452f1af291592dc5a9e8592 song.txt=3acb61474b60cb8a24b7ee7832d66cb9a9f676691e8c65c3386b351e9589e192') then
    Result := False;
  if not LoadSong(Songs, 'Joshua Morin - On the run', 'audio.ogg=5ba89ddf982ee0144b6977c813b86e0f69d773e6593bf0e444ed2349f517a2a8 background.jpg=9c52cb758d41b496655e14f6a2c65f379cac2e114f6c1f68a59839cebe8b1f7c cover.jpg=8ab4efab3043df80acb6b64b9fe1832f16f1e4179f91bba2b683a322e17ad4c8 license.txt=c46831d76c79fc917a40e940d5b20fb29f59d733a2fa74c94b051888dd376630 song.txt=4d05f5070b8755e2bbae267db1eda9cc94bddc429f0a7ee4ab479e3d55a316fb') then
    Result := False;
  if not LoadSong(Songs, 'Shearer - In My Hand', 'audio.mp3=944757966ec262e942e19d8a23dcd512eb32ff7b682fbb9222022c35b00e2439 background.jpg=5e56eb01df625b6ad9c3b8bd00e8968000b17a06e9a4ff12751a0dbe5479f9a3 cover.jpg=7e55d970bc4ac549495361d72f07f40dda8deefd175f761d54e28867f9ef108a license.txt=5db0bdbfe469833726379090f21233d03a9a6c6d43dca768dc9d4dc5799095e8 song.txt=0a377ac66246e38485e21973cf980e44a61df0ba0c105cd6b49dd2766471fda7') then
    Result := False;
end;
