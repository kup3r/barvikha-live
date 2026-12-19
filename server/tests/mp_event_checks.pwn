stock QMPEvents() {
    new cmd[95],account=gA[0][aID],base=qCash[0],query[260],originalSession=gA[0][aSession];
    new Float:ox0=qPos[0][0],Float:oy0=qPos[0][1],Float:oz0=qPos[0][2],Float:ox1=qPos[1][0],Float:oy1=qPos[1][1],Float:oz1=qPos[1][2];
    new Float:oldHp=qHealth[0],Float:oldArmour=qArmour[0],Float:cacheHp=gA[0][aHealth],Float:cacheArmour=gA[0][aArmour];
    new oldWorld0=qWorld[0],oldWorld1=qWorld[1],oldInterior0=qInterior[0],oldInterior1=qInterior[1],lastSave=gLastSave[0];
    qMPAmmo[0]=0;qMPAmmo[1]=0;gAdminWorldGrantTime[1]=0;
    QJobPlace(0,4);QJobPlace(1,4);gSpawned[0]=true;gSpawned[1]=true;
    BVStaff_Close(0);BVStaff_Close(1);BVMP_Command(0,"/mp create 20 2");
    Check(!gMP[mpID],"ordinary player cannot create a staff event");
    Check(BVStaff_Unlock(1),"authorized host starts active staff session");
    BVMP_Command(1,"/mp create 14 2");Check(!gMP[mpID],"event radius respects bounds");
    BVMP_Command(1,"/mp create 20 2");new event=gMP[mpID];
    Check(event>0 && gMP[mpPhase]==1,"staff create opens a durable-ID event in signup phase");
    format(cmd,sizeof cmd,"/mp join %d",event);BVMP_Command(0,cmd);
    Check(!gMPMember[0][mmJoined],"knowing event number does not bypass invitation");
    BVMP_Command(0,"/mp open");Check(!gMP[mpPublic],"guest cannot open signup");
    BVMP_Command(1,"/mp open");qWorld[0]=31;BVMP_Command(0,cmd);qWorld[0]=0;
    Check(gMP[mpPublic] && !gMPMember[0][mmJoined],"public signup still requires the right world");
    BVMP_Command(0,cmd);Check(gMPMember[0][mmJoined]>0,"nearby player can join public event without invite");
    BVMP_Command(0,"/mp leave");BVMP_Command(1,"/mp lock");BVMP_Command(0,cmd);
    Check(!gMP[mpPublic] && !gMPMember[0][mmJoined],"lock restores invite-only signup");
    qWorld[0]=30;BVMP_Command(1,"/mp invite 0");Check(!gMPMember[0][mmEvent],"different world is outside invitation scope");qWorld[0]=0;
    BVMP_Command(1,"/mp invite 0");gA[0][aSession]++;
    BVMP_Command(0,cmd);gA[0][aSession]=originalSession;
    Check(!gMPMember[0][mmJoined],"invite cannot be accepted from another session");
    qInterior[0]=5;BVMP_Command(0,cmd);qInterior[0]=0;
    Check(!gMPMember[0][mmJoined],"different interior denies invitation acceptance");
    BVMP_Command(0,cmd);Check(gMPMember[0][mmJoined]>0,"matching invite and nearby real slot join voluntarily");
    BVMP_Command(1,"/mp start");Check(gMP[mpPhase]==2,"host starts the voluntarily joined event");
    new Float:hostHp=qHealth[1];qHealth[0]=74.0;qArmour[0]=11.0;gA[0][aHealth]=74.0;gA[0][aArmour]=11.0;
    BVMP_Command(1,"/mp hp 0");Check(qHealth[0]==74.0,"event health effect cannot kill any participant");
    BVMP_Command(1,"/mp hp 91");BVMP_Command(1,"/mp armour 27");
    Check(qHealth[0]==91.0 && qArmour[0]==27.0 && qHealth[1]==hostHp,"group effect touches only a joined participant, not the nonparticipant host");
    Check(BV_Begin() && BVAuth_Save(0),"temporary event vitals can pass through canonical save");
    format(query,sizeof query,"SELECT count(*) AS value FROM accounts WHERE id=%d AND health=74 AND armour=11",account);
    Check(Scalar(query)==1,"canonical save persists original values rather than temporary event boost");
    BV_Rollback();gLastSave[0]=lastSave;
    BVMP_Command(1,"/mp freeze 1");BVMP_Command(1,"/mp gear 15");BVMP_Command(1,"/mp gear 15");
    Check(!qControllable[0] && qMPAmmo[0]==15 && qMPAmmo[1]==0,"freeze and nonstacking temporary gear respect admission");
    new grants=qGameWeaponGrants;
    BVAdminWorld_Command(1,"/givegun 0 22 9");
    Check(qGameWeaponGrants==grants && qMPAmmo[0]==15,"normal grant cannot mix with temporary event gear");
    qWorld[0]=50;BVMP_Command(1,"/mp hp 80");qWorld[0]=0;
    Check(!gMPMember[0][mmEvent] && qHealth[0]==74.0 && qArmour[0]==11.0 && qControllable[0] && !qMPAmmo[0],
        "scope loss prevents new effect and restores original vitals, controls and only event gear");
    BVMP_Command(1,"/mp close");

    QJobPlace(0,4);QJobPlace(1,4);BVMP_Command(1,"/mp create 20 2");event=gMP[mpID];
    BVMP_Command(1,"/mp invite 0");format(cmd,sizeof cmd,"/mp join %d",event);BVMP_Command(0,cmd);BVMP_Command(1,"/mp start");
    BVMP_Command(0,"/mp prize 1 44 Чужой организатор");Check(!gMPPrize[mpqTicket],"nonhost cannot prepare prize");
    BVMP_Command(1,"/mp prize 0 44 Тест честного приза");new ticket=gMPPrize[mpqTicket];
    Check(ticket>0 && qCash[0]==base,"prize proposal alone does not transfer cash");
    format(cmd,sizeof cmd,"/mp confirm %d",ticket);BVMP_Command(0,cmd);Check(qCash[0]==base && gMPPrize[mpqTicket]==ticket,"nonhost cannot confirm known prize code");
    Check(BV_SQL("CREATE TEMP TRIGGER qa_mp_prize_fail BEFORE INSERT ON audit WHEN NEW.kind='mp_prize' BEGIN SELECT RAISE(ABORT,'fixture'); END"),"late real prize audit failure fixture");
    BVMP_Command(1,cmd);BV_SQL("DROP TRIGGER qa_mp_prize_fail");
    Check(qCash[0]==base && gMP[mpID]==event && Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause='mp_prize'")==0,
        "audit failure rolls back both balance and ledger, leaving a new proposal possible");
    BVMP_Command(1,"/mp prize 0 44 Повторная проверка");new nextTicket=gMPPrize[mpqTicket];
    BVMP_Command(1,cmd);Check(nextTicket!=ticket && gMPPrize[mpqTicket]==nextTicket && qCash[0]==base,"stale prize code cannot confirm newer proposal");
    format(cmd,sizeof cmd,"/mp confirm %d",nextTicket);BVMP_Command(1,cmd);BVMP_Command(1,cmd);
    Check(!gMP[mpID] && qCash[0]==base+44 && Scalar("SELECT count(*) AS value FROM wallet_ledger WHERE cause='mp_prize' AND amount=44")==1,
        "one exact authorized confirmation awards one prize, ends event and consumes proof");

    QJobPlace(0,4);QJobPlace(1,4);BVMP_Command(1,"/mp create 20 1");event=gMP[mpID];
    BVMP_Command(1,"/mp invite 0");format(cmd,sizeof cmd,"/mp join %d",event);BVMP_Command(0,cmd);BVMP_Command(1,"/mp start");
    BVMP_Command(1,"/mp freeze 1");gMP[mpUntil]=gettime();BVMP_Pulse(gettime());
    Check(!gMP[mpID] && !gMPMember[0][mmEvent] && qControllable[0],"expiry cleans admitted participant and unfreezes controls");
    format(query,sizeof query,"UPDATE accounts SET cash=%d WHERE id=%d",base,account);BV_SQL(query);BV5_SyncCash(account);
    qHealth[0]=oldHp;qArmour[0]=oldArmour;gA[0][aHealth]=cacheHp;gA[0][aArmour]=cacheArmour;
    QPos(0,ox0,oy0,oz0);QPos(1,ox1,oy1,oz1);qWorld[0]=oldWorld0;qWorld[1]=oldWorld1;qInterior[0]=oldInterior0;qInterior[1]=oldInterior1;BVStaff_Close(1);
}
