// Disposable gamemode for a synthetic ReLive schema-6 import; never production.
#include <open.mp>
#include <omp-mysql>
#include "runtime_probe_fixture.inc"

new MySQL:gProbeDatabase;
new PreparedStatement:gProbeAccount;
new gProbeChecks,gProbeFailures;
new bool:gProbeFinished;

stock bool:Probe_Check(bool:ok,const label[]) {
    gProbeChecks++;
    if(!ok)gProbeFailures++;
    printf("RELIVE_MYSQL_CHECK %s %s",ok ? "PASS":"FAIL",label);
    return ok;
}

stock Probe_Finish() {
    if(gProbeFinished)return;
    gProbeFinished=true;
    if(gProbeAccount!=MYSQL_INVALID_STMT){mysql_stmt_close(gProbeAccount);gProbeAccount=MYSQL_INVALID_STMT;}
    if(gProbeDatabase!=MYSQL_INVALID_HANDLE){mysql_close(gProbeDatabase);gProbeDatabase=MYSQL_INVALID_HANDLE;}
    printf("RELIVE_MYSQL_RESULT checks=%d failures=%d",gProbeChecks,gProbeFailures);
}

stock bool:Probe_Exec(const query[]) {
    new ResultSet:result=mysql_execute_sync(gProbeDatabase,query);
    if(result==MYSQL_INVALID_CACHE)return false;
    mysql_rs_release(result);
    return true;
}

stock Probe_Int(const query[]) {
    new value=-1,ResultSet:result=mysql_execute_sync(gProbeDatabase,query);
    if(result==MYSQL_INVALID_CACHE)return -1;
    if(mysql_rs_num_rows()!=1 || !mysql_rs_get_int(0,0,value))value=-1;
    mysql_rs_release(result);
    return value;
}

// Use only temporary tables. The idempotency key is constant in this deliberately
// single-session fixture; 'applied' models exactly-once debit for an existing order.
stock bool:Probe_Debit(amount) {
    if(!Probe_Exec("START TRANSACTION"))return false;
    new query[220],stored;
    format(query,sizeof query,"INSERT INTO relive_probe_orders(operation_id,amount,applied) VALUES (1,%d,0) ON DUPLICATE KEY UPDATE operation_id=operation_id",amount);
    if(!Probe_Exec(query)){Probe_Exec("ROLLBACK");return false;}
    stored=Probe_Int("SELECT amount FROM relive_probe_orders WHERE operation_id=1 FOR UPDATE");
    if(stored!=amount){Probe_Exec("ROLLBACK");return false;}
    new applied=Probe_Int("SELECT applied FROM relive_probe_orders WHERE operation_id=1 FOR UPDATE");
    if(applied!=0 && applied!=1){Probe_Exec("ROLLBACK");return false;}
    if(!applied){
        format(query,sizeof query,"UPDATE relive_probe_balance SET cash=cash-%d WHERE id=1 AND cash>=%d",amount,amount);
        if(!Probe_Exec(query) || Probe_Int("SELECT ROW_COUNT()")!=1 ||
           !Probe_Exec("UPDATE relive_probe_orders SET applied=1 WHERE operation_id=1") || Probe_Int("SELECT ROW_COUNT()")!=1){
            Probe_Exec("ROLLBACK");return false;
        }
    }
    if(!Probe_Exec("COMMIT")){Probe_Exec("ROLLBACK");return false;}
    return true;
}

forward Probe_AccountLoaded();
public Probe_AccountLoaded() {
    new account,cash,bank,lastLogin;
    new bool:match=mysql_rs_num_rows()==1 &&
        mysql_rs_get_int_by(0,"id",account) && mysql_rs_get_int_by(0,"cash",cash) &&
        mysql_rs_get_int_by(0,"bank",bank) && mysql_rs_get_int_by(0,"last_login",lastLogin) &&
        account==PROBE_ACCOUNT && cash==PROBE_CASH && bank==PROBE_BANK && lastLogin==PROBE_LAST_LOGIN;
    if(!Probe_Check(match,"prepared_account_readback")){Probe_Finish();return 1;}
    mysql_stmt_close(gProbeAccount);gProbeAccount=MYSQL_INVALID_STMT;

    new query[160];
    format(query,sizeof query,"SELECT COALESCE(MAX(family_id),0) FROM family_members WHERE account_id=%d",PROBE_ACCOUNT);
    if(!Probe_Check(Probe_Int(query)==PROBE_FAMILY,"imported_family_membership")){Probe_Finish();return 1;}
    new connection=Probe_Int("SELECT CONNECTION_ID()");
    if(!Probe_Check(connection>0,"primary_connection_identity") ||
       !Probe_Check(Probe_Exec("CREATE TEMPORARY TABLE relive_probe_balance(id INT PRIMARY KEY,cash INT NOT NULL) ENGINE=InnoDB"),"temporary_balance") ||
       !Probe_Check(Probe_Exec("CREATE TEMPORARY TABLE relive_probe_orders(operation_id INT PRIMARY KEY,amount INT NOT NULL,applied TINYINT NOT NULL) ENGINE=InnoDB"),"temporary_journal") ||
       !Probe_Check(Probe_Exec("INSERT INTO relive_probe_balance VALUES(1,100)"),"temporary_fixture")){
        Probe_Finish();return 1;
    }

    new bool:begun=Probe_Exec("START TRANSACTION");
    if(!Probe_Check(begun && Probe_Int("SELECT CONNECTION_ID()")==connection,"same_session_transaction") ||
       !Probe_Check(Probe_Exec("UPDATE relive_probe_balance SET cash=95 WHERE id=1") &&
                   Probe_Int("SELECT cash FROM relive_probe_balance WHERE id=1")==95,"read_own_uncommitted_update") ||
       !Probe_Check(Probe_Exec("ROLLBACK") &&
                   Probe_Int("SELECT cash FROM relive_probe_balance WHERE id=1")==100,"rollback_restores_balance")){
        Probe_Finish();return 1;
    }

    Probe_Check(Probe_Debit(7) && Probe_Int("SELECT cash FROM relive_probe_balance WHERE id=1")==93,"commit_applies_debit");
    Probe_Check(Probe_Debit(7) && Probe_Int("SELECT cash FROM relive_probe_balance WHERE id=1")==93 &&
                Probe_Int("SELECT COUNT(*) FROM relive_probe_orders WHERE applied=1")==1,"replayed_order_not_debited_twice");
    Probe_Check(!Probe_Debit(8) && Probe_Int("SELECT cash FROM relive_probe_balance WHERE id=1")==93 &&
                Probe_Int("SELECT amount FROM relive_probe_orders WHERE operation_id=1")==7,"conflicting_replay_rejected");
    Probe_Check(Probe_Int("SELECT CONNECTION_ID()")==connection,"same_session_after_commit_and_replay");
    Probe_Finish();return 1;
}

main() {}
public OnGameModeInit() {
    mysql_debug(false);
    gProbeDatabase=mysql_connect_config("mysql-runtime-probe.ini");
    if(!Probe_Check(gProbeDatabase!=MYSQL_INVALID_HANDLE,"verified_tls_connection")){
        Probe_Finish();return 1;
    }
    new cipher[90];
    mysql_get_tls_cipher(cipher,sizeof cipher,gProbeDatabase);
    if(!Probe_Check(mysql_is_tls_enabled(gProbeDatabase) && cipher[0]!=EOS,"tls_negotiated")){
        Probe_Finish();return 1;
    }
    gProbeAccount=mysql_prepare(gProbeDatabase,"SELECT id,cash,bank,last_login FROM accounts WHERE login_key=?");
    if(!Probe_Check(gProbeAccount!=MYSQL_INVALID_STMT,"prepared_account_query") ||
       !Probe_Check(mysql_stmt_set_string(gProbeAccount,1,PROBE_LOGIN_KEY)!=0,"bound_fixture_login_key") ||
       !Probe_Check(mysql_stmt_execute(gProbeAccount,"Probe_AccountLoaded")!=0,"scheduled_account_query")){
        Probe_Finish();return 1;
    }
    return 1;
}
public OnGameModeExit(){Probe_Finish();return 1;}
// Even the default test listener is not available to players.
public OnPlayerConnect(playerid){Kick(playerid);return 1;}
