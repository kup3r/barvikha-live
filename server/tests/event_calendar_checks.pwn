// All players, accounts and events below belong to the isolated two-process test fixture.
stock QCalCard(p,row=0){BVCal_Menu(p);QJobSendDialog(p,qDialog[p],1,row);return qDialog[p];}
stock QCalendarChecks(){
    new wallet=Scalar("SELECT count(*) AS value FROM wallet_ledger"),cash=qCash[1],mp=gMP[mpID],gps=gGPSNext[1],
        gpsOwner=gGPSJobRun[1],bool:manual=gGPSManual[1],count,old,id,cmd[70];
    Check(gCalReady && BVCal_Command(1,"/calendar") && !BVCal_Command(1,"/calendarx") &&
        strfind(qDialogBody[1],"Предстоящих встреч пока нет")>=0,"calendar opens empty without publishing or creating any fixture");
    BVCal_Command(1,"/calendar create 1 5 60");
    BVCal_Command(0,"/calendar create 0 5 60");BVCal_Command(0,"/calendar create 1 3 60");
    BVCal_Command(0,"/calendar create 1 5 9");BVCal_Command(0,"/calendar create 2 4 1441");
    Check(!Scalar("SELECT count(*) AS value FROM city_calendar_events"),"calendar rejects locked staff, bad topic/site and both delay bounds");
    BVCal_Command(0,"/calendar create 3 5 60");id=Scalar("SELECT id AS value FROM city_calendar_events");
    Check(id>0 && !BVCal_Create(0,1,8,80) && Scalar("SELECT count(*) AS value FROM city_calendar_events")==1,
        "calendar accepts a curated future meetup and rejects immediate duplicate publication");
    old=QCalCard(1);
    Check(strfind(qDialogTitle[1],"Прогулка для новичков")>=0 && strfind(qDialogBody[1],"Записаться")>=0 &&
        strfind(qDialogBody[1],"Железнодорожный вокзал")>=0 && gGPSNext[1]==gps,"calendar detail resolves real place; merely opening does not replace GPS");
    gA[1][aSession]++;QJobSendDialog(1,old,1,0);gA[1][aSession]--;
    old=QCalCard(1);gAuthEpoch[1]++;QJobSendDialog(1,old,1,0);gAuthEpoch[1]--;
    old=QCalCard(1);gCalForm[1][calAt]-=60;QJobSendDialog(1,old,1,0);
    Check(!Scalar("SELECT count(*) AS value FROM city_calendar_rsvps"),"calendar old account epoch, changed session or expired form never signs up");
    old=QCalCard(1);QJobSendDialog(1,old,1,0);QJobSendDialog(1,old,1,0);
    Check(Scalar("SELECT count(*) AS value FROM city_calendar_rsvps WHERE account_id=2")==1 && !BVCal_Rsvp(1,id,true) &&
        strfind(qDialogBody[1],"Вы записаны")>=0 && strfind(qDialogBody[1],"1/50")>=0,"calendar RSVP is idempotent per event and account; old reply cannot withdraw");
    old=QCalCard(0);
    Check(strfind(qDialogBody[0],"Вы не записаны")>=0 && strfind(qDialogBody[0],"1/50")>=0 &&
        !BVCal_Rsvp(0,id,false),"another attendee sees only the same aggregate and cannot withdraw someone else");
    QJobSendDialog(1,qDialog[1],1,0);
    Check(!Scalar("SELECT count(*) AS value FROM city_calendar_rsvps") && strfind(qDialogBody[1],"Вы не записаны")>=0,
        "one player can withdraw their own RSVP from detail and the capacity updates");
    QJobSendDialog(0,old,1,1);
    Check(gGPSNext[0]==5,"requesting calendar route selects that event's existing public GPS");
    BV2_GPS(0,0);
    old=QCalCard(0);
    BV_SQL("CREATE TRIGGER qa_calendar_stop BEFORE INSERT ON city_calendar_rsvps BEGIN SELECT RAISE(ABORT,'fixture'); END");
    QJobSendDialog(0,old,1,0);BV_SQL("DROP TRIGGER qa_calendar_stop");
    Check(!Scalar("SELECT count(*) AS value FROM city_calendar_rsvps") && !gInTransaction,"calendar SQLite write failure rolls back and leaves RSVP unchanged");
    Check(BVCal_Rsvp(1,id,true) && !BVCal_Cancel(1,id),"re-registration works, and locked Founder cannot cancel another host's event");
    // Negative IDs are synthetic FK fixtures; they do not advance account sequences or represent real accounts.
    new fill[210];
    Check(BV_SQL("WITH RECURSIVE a(n) AS (VALUES(-49) UNION ALL SELECT n+1 FROM a WHERE n< -1) INSERT INTO accounts(id,login_key,login_hex,password_hash,rus_hex,rus_enabled,created_at,updated_at) SELECT n,'qa_cal_'||n,'','','',0,0,0 FROM a"),"prepare isolated calendar capacity boundary");
    format(fill,sizeof fill,"INSERT INTO city_calendar_rsvps SELECT %d,id FROM accounts WHERE id BETWEEN -49 AND -1",id);
    Check(BV_SQL(fill) && !BVCal_Rsvp(0,id,true) && Scalar("SELECT count(*) AS value FROM city_calendar_rsvps")==50 &&
        BVCal_Rsvp(1,id,false) && BVCal_Rsvp(0,id,true) && !BVCal_Rsvp(1,id,true),"50-seat calendar is full; withdrawal exposes exactly one place");
    Check(BVCal_Rsvp(0,id,false) && BVCal_Rsvp(1,id,true) &&
        BV_SQL("DELETE FROM city_calendar_rsvps WHERE account_id BETWEEN -49 AND -1") &&
        BV_SQL("DELETE FROM accounts WHERE id BETWEEN -49 AND -1"),"capacity fixture is removed and original reservation restored");
    BV_SQL("UPDATE city_calendar_events SET created=created-121");
    count=BVCal_Create(0,2,8,80);old=QCalCard(0,1);
    format(cmd,sizeof cmd,"/calendar cancel %d",count);BVCal_Command(0,cmd);QJobSendDialog(0,old,1,0);
    Check(count>0 && !BVCal_Rsvp(0,count,true) && Scalar("SELECT count(*) AS value FROM city_calendar_rsvps")==1 &&
        Scalar("SELECT count(*) AS value FROM audit WHERE kind='calendar_cancelled'")==1,"owner cancellation closes that specific entry; a stale detail cannot RSVP");
    BV_SQL("UPDATE city_calendar_events SET created=created-121");
    count=BVCal_Create(0,1,4,100);old=QCalCard(0,1);
    BV_SQL("UPDATE city_calendar_events SET created=1,starts=2 WHERE topic=1");QJobSendDialog(0,old,1,0);
    Check(count>0 && !BVCal_Rsvp(0,count,true) && Scalar("SELECT count(*) AS value FROM city_calendar_rsvps")==1,
        "when an event starts its outstanding form and new RSVPs expire");
    Check(cash==qCash[1] && wallet==Scalar("SELECT count(*) AS value FROM wallet_ledger") && mp==gMP[mpID] &&
        gps==gGPSNext[1] && manual==gGPSManual[1] && gpsOwner==gGPSJobRun[1],"calendar leaves money, live /mp and non-navigating player's route untouched");
}
stock QCalendarRestart(){
    new now=gettime(),q[245];
    format(q,sizeof q,"SELECT count(*) AS value FROM city_calendar_events e JOIN city_calendar_rsvps r ON r.event_id=e.id WHERE e.cancelled=0 AND e.topic=3 AND e.starts>%d AND r.account_id=2",now);
    Check(gCalReady && Scalar(q)==1 && Scalar("SELECT count(*) AS value FROM city_calendar_rsvps")==1 &&
        Scalar("SELECT count(*) AS value FROM city_calendar_events WHERE cancelled=1")==1,
        "real process restart retains the scheduled meetup, its single RSVP and the host cancellation");
}
