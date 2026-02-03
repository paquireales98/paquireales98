function hydrus_write_atmos(run_dir, kseg, recs, C)
% Escribe ATMOSPH.IN con el mismo formato de tu referencia (Pcp_File_Version=5, 17 columnas).
% run_dir: carpeta del caso
% kseg   : solo para comentario en la cabecera
% recs   : struct con vectores columna del segmento:
%          .Prec_mm [qx1]  (lluvia)
%          .Evap_mm [qx1]  (E_pot suelo, FAO)
%          .Tpot_mm [qx1]  (T_pot cultivo, FAO)
%          .Irr_mm  [qx1]  (riego)
%          opcionales (escalares): .hCritA_cm, .tTop_C, .tBot_C
%          opcionales (fila 1xN):  .cTop (N<=3), .cBot (N<=3)
% C      : config (usa C.selector_in.hCritS_cm, C.atmosph_in.tTop/Tmin si faltan)

    q = numel(recs.Prec_mm);
    assert(all([numel(recs.Evap_mm), numel(recs.Tpot_mm), numel(recs.Irr_mm)] )==q, ...
        'recs: las series deben tener la misma longitud.');

    % ---- Unidades HYDRUS ----
    % mm -> cm   (láminas)
    Prec_cm = (recs.Prec_mm + recs.Irr_mm) / 10;
    % mm/d -> cm/d   (tasas)
    rSoil   = recs.Evap_mm / 10;
    rRoot   = recs.Tpot_mm / 10;

    % ---- Parámetros por defecto si no vienen en recs ----
    if isfield(recs,'hCritA_cm'), hCritA = recs.hCritA_cm; 
    elseif isfield(C,'selector_in') && isfield(C.selector_in,'hCritA_cm')
        hCritA = abs(C.selector_in.hCritA_cm);           % usa tu config
    else
        hCritA = 1e5;                                    % valor “no limitante”
    end

    if isfield(recs,'tTop_C'),  tTop = recs.tTop_C; else, tTop = C.atmosph_in.tTop; end
    if isfield(recs,'tBot_C'),  tBot = recs.tBot_C; else
        % si no tienes tBot explícita, usa Tmin media de tu config
        tBot = C.atmosph_in.Tmin;
    end

    % Concentraciones (hasta 3 solutos)
    cTop = zeros(1,3); cBot = zeros(1,3);
    if isfield(recs,'cTop'), cTop(1:numel(recs.cTop)) = recs.cTop(:).'; end
    if isfield(recs,'cBot'), cBot(1:numel(recs.cBot)) = recs.cBot(:).'; end

    % tAtm en días (final del intervalo)
    if C.sim.timebase=="hour"
        tAtm = (1:q).'/24;   % 1 h, 2 h, ..., 24 h => 1 día
    else
        tAtm = (1:q).';      % 1,2,... días
    end

    % ---- Escritura del archivo ----
    f = fullfile(run_dir, 'ATMOSPH.IN');
    fid = fopen(f, 'w'); assert(fid>0, 'No se pudo abrir ATMOSPH.IN para escritura.');
    cleanup = onCleanup(@() fclose(fid));

    % Cabecera exacta de tu referencia
    fprintf(fid, 'Pcp_File_Version=5 \n');
    fprintf(fid, '*** BLOCK I: ATMOSPHERIC INFORMATION  **********************************\n');
    fprintf(fid, '   MaxAL                    (MaxAL = number of atmospheric data-records)\n');
    fprintf(fid, '%7d\n', q);
    fprintf(fid, ' DailyVar  SinusVar  lLay  lBCCycles lInterc lHeadInt lDummy  lDummy  lDummy  lDummy\n');
    fprintf(fid, '       t       f       f       f       f       f       f       f       f       f\n');
    fprintf(fid, ' hCritS                 (max. allowed pressure head at the soil surface)\n');
    fprintf(fid, '%7g\n', C.selector_in.hCritS_cm);
    fprintf(fid, ['       tAtm        Prec       rSoil       rRoot      hCritA',...
                   '          rB          hB          ht        tTop        tBot        Ampl',...
                   '        cTop1        cTop2        cTop3        cBot1        cBot2        cBot3\n']);

    % Filas (17 columnas)
    for i = 1:q
        fprintf(fid, ...
           ['%12.6f %12.6f %12.6f %12.6f %12.6f %12.6f %12.6f %12.6f ',...
            '%12.6f %12.6f %12.6f %12.6f %12.6f %12.6f %12.6f %12.6f %12.6f\n'], ...
            tAtm(i), Prec_cm(i), rSoil(i), rRoot(i), hCritA, ...
            0.0, 0.0, 0.0,  tTop,  tBot, 0.0, ...
            cTop(1), cTop(2), cTop(3), cBot(1), cBot(2), cBot(3));
    end
    fprintf(fid, 'end*** END OF INPUT FILE ''ATMOSPH.IN'' **********************************\n');
end