// Social board fixture: actual dialog handler, real SQLite, simulated players.
stock QClassifieds() {
    new cmd[]="/ads",input[1],account=gA[1][aID],cash=qCash[1],owner,kind,site,expires,query[170];
    Check(gAdsReady,"classifieds schema is ready after core store startup");
    BVAds_Command(1,cmd);new menu=qDialog[1];
    Check(qDialogStyle[1]==_:DIALOG_STYLE_LIST && !strcmp(qDialogTitle[1],"Доска объявлений"),"the command handler opens the city board");
    OnDialogResponse(1,menu,1,2,input);OnDialogResponse(1,qDialog[1],1,0,input);
    new place=qDialog[1];
    Check(!strcmp(qDialogTitle[1],"Где встречаемся? · на один час"),"posting uses a bounded catalog of public locations");
    OnDialogResponse(1,place,1,1,input);OnDialogResponse(1,place,1,1,input);
    new post=Scalar("SELECT COALESCE(MAX(id),0) AS value FROM rp_classifieds");
    Check(post>0 && BVAds_Read(post,owner,kind,site,expires) && owner==account && kind==1 && site==5 &&
        Scalar("SELECT count(*) AS value FROM rp_classifieds")==1 && qCash[1]==cash,
        "actual posting stores one server-owned category and place; no debit or duplicate");
    Check(!BVAds_Post(1,1,4),"account cooldown blocks another immediate publication");
    BVAds_Command(0,cmd);OnDialogResponse(0,qDialog[0],1,0,input);
    Check(strfind(qDialogBody[0],"Ищу напарника")>=0 && strfind(qDialogBody[0],"Железнодорожный вокзал")>=0,
        "another character can browse the advert and its public meeting point");
    OnDialogResponse(0,qDialog[0],1,0,input);
    new oldGPS=gGPSNext[0],oldRun=gGPSJobRun[0],bool:oldManual=gGPSManual[0],oldWorld=qWorld[0],oldInterior=qInterior[0];
    qWorld[0]=0;qInterior[0]=0;OnDialogResponse(0,qDialog[0],1,-1,input);
    Check(gGPSNext[0]==5 && gGPSManual[0],"detail sets only a canonical player GPS waypoint");
    BV2_ApplyGPS(0,oldGPS);gGPSJobRun[0]=oldRun;gGPSManual[0]=oldManual;qWorld[0]=oldWorld;qInterior[0]=oldInterior;
    Check(!BVAds_Remove(0,post,false) && !BVAds_Remove(1,post,true),
        "neither a stranger nor locked staff can remove a post using the wrong authority");
    BVAds_Command(1,cmd);OnDialogResponse(1,qDialog[1],1,1,input);OnDialogResponse(1,qDialog[1],1,0,input);
    new detail=qDialog[1];OnDialogResponse(1,detail,1,-1,input);OnDialogResponse(1,detail,1,-1,input);
    Check(!BVAds_Read(post,owner,kind,site,expires) &&
        Scalar("SELECT count(*) AS value FROM audit WHERE kind='classified_withdraw'")==1 &&
        !BVAds_Post(1,1,4),"owner withdraws once and cannot evade cooldown by deleting");
    Check(BV_SQL("CREATE TEMP TRIGGER qa_classified_fail BEFORE INSERT ON audit WHEN NEW.kind='classified_post' BEGIN SELECT RAISE(ABORT,'fixture'); END"),
        "classifieds audit-failure fixture installed");
    Check(!BVAds_Post(0,3,8) && Scalar("SELECT count(*) AS value FROM rp_classifieds")==1,
        "failed publication audit rolls back advert");
    BV_SQL("DROP TRIGGER qa_classified_fail");
    Check(BVAds_Post(0,3,8) && Scalar("SELECT count(*) AS value FROM rp_classifieds WHERE kind=3 AND site=8 AND status=0")==1,
        "another account's independent publication remains for real restart");
    format(query,sizeof query,"SELECT count(*) AS value FROM rp_classifieds WHERE account_id=%d AND status=1",account);
    Check(Scalar(query)==1 && qCash[1]==cash,"withdrawal is durable and leaves the owner's cash unchanged");
}
