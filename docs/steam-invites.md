# Steam invites: investigation

The current launcher explicitly starts Dreamcore with `-NoSteam`, and the persistent server uses its own TCP connection. The Steam overlay and a Steam invite are not part of this connection flow today.

Steamworks provides `ISteamFriends::InviteUserToGame`, which carries a connection string, and lobby invitations. The recipient's game must handle the invite callback while running, or the launch arguments when it is not running. See [Steamworks ISteamFriends](https://partner.steamgames.com/doc/api/ISteamFriends) and [Steam matchmaking and lobbies](https://partner.steamgames.com/doc/features/multiplayer/matchmaking).

It is not yet established that Dreamcore's existing Steam app can initialize the required APIs and process these callbacks from this mod, or whether its app configuration permits the desired behavior. That requires testing with two different Steam accounts, ownership of the game, and a Steam-enabled launch. The current `-NoSteam` two-process test does not establish this. Do not rely on test app IDs or imply that the game's developer has approved an integration.
