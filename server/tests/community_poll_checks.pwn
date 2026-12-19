stock QCommunityChecks() {
    new cmd[64],empty[1];
    BVCommunity_Command(1,"/poll");
    Check(!gCommunityPoll && strfind(qDialogBody[1],"Опросов пока нет")>=0,"city poll is discoverable without any active survey");
    BVCommunity_Command(1,"/poll start 1 5");
    Check(!gCommunityPoll,"locked Founder cannot publish city poll");
    BVCommunity_Command(0,"/poll start 0 5");BVCommunity_Command(0,"/poll start 1 4");
    Check(!gCommunityPoll,"city poll rejects invalid topic and too-short duration");
    BVCommunity_Command(0,"/poll start 1 5");BVCommunity_Command(0,"/poll start 2 10");
    Check(gCommunityPoll==1 && gCommunityTopic==1 && BVCommunity_Open(gettime()),"unlocked level 4 publishes one city poll");
    BVCommunity_Command(1,"/poll");
    new dialog=qDialog[1];
    Check(dialog>BV_COMMUNITY_FIRST && qDialogStyle[1]==_:DIALOG_STYLE_TABLIST_HEADERS &&
        strfind(qDialogBody[1],"Автовыставка")>=0 && strfind(qDialogBody[1],"Всего голосов")<0,"active poll shows only curated answer rows, not live totals");
    gA[1][aSession]++;
    OnDialogResponse(1,dialog,1,1,empty);
    gA[1][aSession]--;
    Check(!gCommunityCount,"old login session cannot submit the ballot");
    BVCommunity_Command(1,"/poll");dialog=qDialog[1];
    OnDialogResponse(1,dialog,1,1,empty);
    OnDialogResponse(1,dialog,1,0,empty);
    BVCommunity_Reset(1);BVCommunity_Command(1,"/poll");
    Check(gCommunityCount==1 && gCommunityTotals[1]==1 && gCommunityTotals[0]==0 &&
        strfind(qDialogBody[1],"Вы уже проголосовали")>=0,"ballot is counted once per account despite UI reset and repeat");
    BVCommunity_Command(1,"/poll close");
    Check(BVCommunity_Open(gettime()),"locked Founder cannot close city poll");
    BVCommunity_Command(0,"/poll");dialog=qDialog[0];
    gCommunityUntil=gettime();OnDialogResponse(0,dialog,1,2,empty);BVCommunity_Command(0,"/poll");
    Check(gCommunityCount==1 && !gCommunityTotals[2] && strfind(qDialogBody[0],"Городская викторина: 1")>=0 &&
        strfind(qDialogBody[0],"Всего голосов: 1")>=0,"expiry declines the old ballot and exposes only aggregate results");
    BVCommunity_Command(0,"/poll start 2 5");
    Check(gCommunityPoll==1,"publication cooldown blocks immediate cycling");
    gCommunityPublished-=121;
    format(cmd,sizeof cmd,"/poll start 2 5");BVCommunity_Command(0,cmd);
    BVCommunity_Command(0,"/poll");
    new nextDialog=qDialog[0];
    OnDialogResponse(0,dialog,1,1,empty);
    Check(nextDialog!=dialog && gCommunityIntent[0][ciDialog]==nextDialog &&
        gCommunityPoll==2 && !gCommunityCount,"new poll has a new dialog and old responses cannot consume it");
    BVCommunity_Command(0,"/poll close");
    Check(!BVCommunity_Open(gettime()) && Scalar("SELECT count(*) AS value FROM audit WHERE kind='community_poll_opened'")==2 &&
        Scalar("SELECT count(*) AS value FROM audit WHERE kind='community_poll_closed'")==1,"author can close active second poll and staff operations are audited");
}
