stock QRoleplayScene() {
    new Float:old0[3],Float:old1[3],world=qWorld[1],interior=qInterior[1];
    for(new i=0;i<3;i++){old0[i]=qPos[0][i];old1[i]=qPos[1][i];}
    qWorld[1]=qWorld[0];qInterior[1]=qInterior[0];QPos(0,75.0,75.0,5.0);QPos(1,76.0,75.0,5.0);
    new cash0=qCash[0],cash1=qCash[1],m=qSCount[1];
    Check(!BVScene_Command(0,"/scenex"),"related command prefixes do not dispatch");
    BVScene_Command(0,"/scene 999999");BVScene_Command(0,"/scene 0");
    Check(qSCount[1]==m && !gScenePhase[0],"out-of-range ID and self invite cannot touch peers");
    qWorld[1]++;BVScene_Command(0,"/scene 1");qWorld[1]=qWorld[0];
    qInterior[1]++;BVScene_Command(0,"/scene 1");qInterior[1]=qInterior[0];
    Check(!gScenePhase[0] && qSCount[1]==m,"scene invites never cross world or interior");
    QPos(1,100.0,75.0,5.0);BVScene_Command(0,"/scene 1");QPos(1,76.0,75.0,5.0);
    Check(!gScenePhase[0] && qSCount[1]==m,"large distance blocks an invite");
    BVScene_Command(0,"/scene 1");
    Check(gScenePhase[0]==BV_SCENE_SENT && gScenePhase[1]==BV_SCENE_OFFER && qSCount[1]==m+1,"command invites one peer without enrolling them");
    BVScene_Command(0,"/scene accept 1");BVScene_Command(1,"/scene accept 1");
    Check(gScenePhase[1]==BV_SCENE_OFFER,"wrong player or ID cannot accept consent");
    BVScene_Command(1,"/scene decline 0");
    Check(!gScenePhase[0] && !gScenePhase[1],"decline clears both sides");
    BVScene_Command(0,"/scene 1");
    Check(!gScenePhase[1],"invite spam is rate limited");
    gSceneInviteLast[0]=0;BVScene_Command(0,"/scene 1");
    gSceneStamp[1]-=BV_SCENE_INVITE_MS;BVScene_Command(1,"/scene accept 0");
    Check(!gScenePhase[0] && !gScenePhase[1],"expired invitation cannot be accepted");
    gSceneInviteLast[0]=0;BVScene_Command(0,"/scene 1");
    gA[0][aSession]++;BVScene_Command(1,"/scene accept 0");gA[0][aSession]--;
    Check(!gScenePhase[0] && !gScenePhase[1],"reused session cannot inherit invitation");
    gSceneInviteLast[0]=0;BVScene_Command(0,"/scene 1");BVScene_Command(1,"/scene accept 0");
    Check(gScenePhase[0]==BV_SCENE_ACTIVE && gScenePhase[1]==BV_SCENE_ACTIVE,"both sides active only after explicit acceptance");
    m=qSCount[1];new third=qSCount[2],first=qSCount[0];
    BVScene_Command(0,"/scene roll 20");
    Check(qSCount[1]==m+1 && qSCount[0]==first+1 && qSCount[2]==third && strfind(qSLast[1],"бросок D20")>=0,
        "a server dice result reaches exactly the two participants");
    BVScene_Command(0,"/scene roll 6");Check(qSCount[1]==m+1,"rapid repeated rolls are rate limited");
    qWorld[1]++;BVScene_Command(0,"/scene roll 20");qWorld[1]=qWorld[0];
    Check(!gScenePhase[0] && !gScenePhase[1] && qSCount[1]==m+1,"world change prevents a scene roll and clears session");
    gSceneInviteLast[0]=0;BVScene_Command(0,"/scene 1");BVScene_Command(1,"/scene accept 0");BVScene_Command(1,"/scene leave");
    Check(!gScenePhase[0] && !gScenePhase[1],"one participant may unilaterally leave a scene");
    gSceneInviteLast[0]=0;BVScene_Command(0,"/scene 1");BVScene_Reset(1);
    Check(!gScenePhase[0] && !gScenePhase[1] && qCash[0]==cash0 && qCash[1]==cash1,"disconnect cleanup is bilateral and does not change cash");
    BVScene_Reset(0);qWorld[1]=world;qInterior[1]=interior;
    QPos(0,old0[0],old0[1],old0[2]);QPos(1,old1[0],old1[1],old1[2]);
}
