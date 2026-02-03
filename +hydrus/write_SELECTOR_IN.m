function write_SELECTOR_IN(C, file_path)
% WRITER_SELECTOR_IN - Versión Corregida
% Corrige la ubicación del bloque Bulk.d/DisperL fuera del bucle de solutos.

    fid = fopen(file_path, 'w');
    if fid == -1
        error('No se pudo abrir el archivo SELECTOR.IN para escritura: %s', file_path);
    end

    tf = @(b) ternary_tf(b);

    % --- BLOCK A: BASIC INFORMATION ---
    fprintf(fid, 'Pcp_File_Version=4\n');
    fprintf(fid, '*** BLOCK A: BASIC INFORMATION *****************************************\n');
    fprintf(fid, 'Heading\n');
    fprintf(fid, 'Welcome to HYDRUS-1D\n');
    fprintf(fid, 'LUnit  TUnit  MUnit  (indicated units are obligatory for all input data)\n');
    fprintf(fid, '%s\n', C.selector_in.LUnit);
    fprintf(fid, '%s\n', C.selector_in.TUnit);
    fprintf(fid, '%s\n', C.selector_in.MUnit);

    fprintf(fid, 'lWat   lChem lTemp  lSink lRoot lShort lWDep lScreen lVariabBC lEquil lInverse\n');
    fprintf(fid, ' %c     %c     %c      %c     %c     f      f     t       t         t         f\n', ...
        tf(C.selector_in.lWat), tf(C.selector_in.lChem), tf(C.selector_in.lTemp), ...
        tf(C.selector_in.lSink), tf(C.selector_in.lRoot));

    fprintf(fid, 'lSnow  lHP1   lMeteo  lVapor lActiveU lFluxes lIrrig  lDummy  lDummy  lDummy\n');
    fprintf(fid, ' f       f       %c       f       f       %c       f       f       f       f\n', ...
        tf(C.selector_in.lMeteo), tf(C.selector_in.lFluxes));

    fprintf(fid, 'NMat    NLay  CosAlpha\n');
    fprintf(fid, '  1       1       1\n');

    % --- BLOCK B: WATER FLOW INFORMATION ---
    fprintf(fid, '*** BLOCK B: WATER FLOW INFORMATION ************************************\n');
    fprintf(fid, 'MaxIt   TolTh   TolH       (maximum number of iterations and tolerances)\n');
    fprintf(fid, '%4d%9.2f%7.1f\n', C.selector_in.maxIt, C.selector_in.TolTh, C.selector_in.TolH);

    fprintf(fid, 'TopInf WLayer KodTop InitCond lInitW\n');
    fprintf(fid, ' t     f      -1       t       t\n');

    fprintf(fid, 'BotInf qGWLF FreeD SeepF KodBot DrainF  hSeep\n');
    if strcmpi(C.bottom.mode, 'free_drainage')
        fprintf(fid, ' f     f     t     f     -1      f      0\n');
    else
        fprintf(fid, ' f     f     f     f     -1      f      0\n');
    end

    fprintf(fid, '    hTab1   hTabN\n');
    fprintf(fid, '    1e-006   10000\n');
    fprintf(fid, '    Model   Hysteresis\n');
    fprintf(fid, '      0          0\n'); 

    fprintf(fid, '   thr     ths    Alfa      n         Ks       l\n');
    fprintf(fid, '    %.3g    %.3g   %.4g    %.3g      %.2f     %.3g \n', ...
        C.soil.theta_r, C.soil.theta_s, C.soil.alpha, C.soil.n, C.soil.K_sat, C.soil.l);

    % --- BLOCK C: TIME INFORMATION ---
    fprintf(fid, '*** BLOCK C: TIME INFORMATION ******************************************\n');
    fprintf(fid, '        dt       dtMin       dtMax     DMul    DMul2  ItMin ItMax  MPL\n');
    fprintf(fid, '%11.4g%12.4g%12.4g%8.1f%8.1f%6d%6d%6d\n', ...
        C.time.dt_days, C.time.dtMin_days, C.time.dtMax_days, ...
        C.time.DMul, C.time.DMul2, C.time.ItMin, C.time.ItMax, C.time.MPL);

    fprintf(fid, '      tInit        tMax\n');
    fprintf(fid, '%11.4g%12.4g\n', C.time.tInit_days, C.time.tMax_days);

    fprintf(fid, '  lPrintD  nPrintSteps tPrintInterval lEnter\n');
    fprintf(fid, '     %c%12d%14.4g       f\n', ...
        tf(C.time.lPrintD), C.time.nPrintSteps, C.time.tPrintInterval);

    fprintf(fid, 'TPrint(1),TPrint(2),...,TPrint(MPL)\n');
    fprintf(fid, '%11.4g \n', C.time.TPrint_days);
    
    % --- BLOCK D: ROOT GROWTH INFORMATION ---
    if C.selector_in.lRoot 
        fprintf(fid, '*** BLOCK D: ROOT GROWTH INFORMATION ***********************************\n');
        fprintf(fid, 'iRootDepthEntry\n');
        fprintf(fid, '        0\n'); 
    end

    % --- BLOCK F: SOLUTE TRANSPORT INFORMATION (CORREGIDO) ---
    if C.selector_in.lChem
        NS = C.selector_in.NS;
        fprintf(fid, '*** BLOCK F: SOLUTE TRANSPORT INFORMATION *****************************************************\n');
        fprintf(fid, ' Epsi  lUpW  lArtD lTDep    cTolA    cTolR   MaxItC    PeCr  No.Solutes  lTort   iBacter   lFiltr  nChPar\n');
        fprintf(fid, '  0.5     f     f     t         0         0     1        2%9d       t       0        f       16\n', NS);

        fprintf(fid, 'iNonEqul lWatDep lDualNEq lInitM  lInitEq lTort lDummy  lDummy  lDummy  lDummy  lCFTr\n');
        fprintf(fid, '   0       t       f       f       f       f       t       f       f       f       f\n');

        % --- [CORRECCIÓN] ESTA SECCIÓN VA FUERA DEL BUCLE ---
        % Propiedades del material (Bulk Density y Dispersividad)
        % Se definen una vez para los NMat materiales (aquí NMat=1)
        BulkD = 1.5;   % Valor típico (podría venir de C.soil)
        DispL = 0.5;   % Valor de tu archivo original (10.0 en tu config nueva, edita si prefieres 10)
        
        fprintf(fid, '     Bulk.d.     DisperL.      Frac      Mobile WC (1..NMat)\n');
        fprintf(fid, '      %.2f         %.2f           1           0 \n', BulkD, DispL);
        % ----------------------------------------------------

        % --- BUCLE PARA PROPIEDADES ESPECÍFICAS DE CADA SOLUTO ---
        for i = 1:NS
            if isfield(C, 'solutes') && length(C.solutes) >= i
                S = C.solutes(i);
            else
                % Fallback de seguridad
                warning('Falta configuración para soluto %d, usando defaults cero.', i);
                S = struct('DifW',0,'DifG',0,'Ks',0,'Nu',0,'Beta',1,'Henry',0,...
                           'SnkL1',0,'SnkS1',0,'SnkG1',0,'SnkL1p',0,'SnkS1p',0,'SnkG1p',0,...
                           'SnkL0',0,'SnkS0',0,'SnkG0',0,'Alfa',0);
            end

            % 1. Difusión
            fprintf(fid, '         DifW       DifG                n-th solute\n');
            fprintf(fid, '       %.4f           %.4f \n', S.DifW, S.DifG);

            % 2. Reacción (Sink terms)
            fprintf(fid, '         Ks          Nu        Beta       Henry       SnkL1       SnkS1       SnkG1       SnkL1''      SnkS1''      SnkG1''      SnkL0       SnkS0       SnkG0        Alfa\n');
            fprintf(fid, '       %.4g      %.4g      %.4g      %.4g      %.4g      %.4g      %.4g      %.4g      %.4g      %.4g      %.4g      %.4g      %.4g      %.4g \n', ...
                S.Ks, S.Nu, S.Beta, S.Henry, ...
                S.SnkL1, S.SnkS1, S.SnkG1, ...
                S.SnkL1p, S.SnkS1p, S.SnkG1p, ...
                S.SnkL0, S.SnkS0, S.SnkG0, S.Alfa);
        end

        % Sección de dependencia de temperatura
        fprintf(fid, 'Temperature Dependence\n');
        for i = 1:NS
             fprintf(fid, '         DifW       DifG                n-th solute\n');
             fprintf(fid, '          0           0 \n');
             fprintf(fid, '         Ks          Nu        Beta       Henry       SnkL1       SnkS1       SnkG1       SnkL1''      SnkS1''      SnkG1''      SnkL0       SnkS0       SnkG0        Alfa\n');
             fprintf(fid, '          0           0           0           0           0           0           0           0           0           0           0           0           0           0 \n');
        end
        
        % Sección de dependencia de contenido de agua
        fprintf(fid, 'Water Content Dependence\n');
        fprintf(fid, 'Number of Parameters\n');
        fprintf(fid, '          9\n');
        for i = 1:NS
             fprintf(fid, '      SnkL1       SnkS1       SnkG1       SnkL1''      SnkS1''      SnkG1''      SnkL0       SnkS0       SnkG0\n');
             fprintf(fid, '        0.7           0           0         0.7           0           0           0           0           0 \n');
             fprintf(fid, '        -89           0           0         -89           0           0           0           0           0 \n');
        end

        % Boundary Conditions para Solutos
        fprintf(fid, '      kTopSolute  SolTop    kBotSolute  SolBot\n');
        fmt = ['         -1' repmat('           0', 1, 2*NS+1) '\n']; 
        fprintf(fid, fmt);

        fprintf(fid, '      tPulse\n');
        fprintf(fid, '%11.4g\n', C.time.dt_days);
    end

    % --- BLOCK G: ROOT WATER UPTAKE INFORMATION ---
    fprintf(fid, '*** BLOCK G: ROOT WATER UPTAKE INFORMATION *****************************\n');
    fprintf(fid, '     Model  (0 - Feddes, 1 - S shape)  cRootMax    OmegaC\n');
    fprintf(fid, '        0                                1000        1000        1000           1\n');

    fprintf(fid, '       P0       P2H       P2L       P3          r2H        r2L\n');
    fprintf(fid, '%9d%10d%10d%10d%12.1f%12.1f\n', ...
        C.selector_in.Feddes.P0, C.selector_in.Feddes.P2H, C.selector_in.Feddes.P2L, ...
        C.selector_in.Feddes.P3, C.selector_in.Feddes.r2H, C.selector_in.Feddes.r2L);

    fprintf(fid, 'POptm(1),POptm(2),...,POptm(NMat)\n');
    fprintf(fid, '%8.3g \n', C.selector_in.Feddes.POpt);

    fprintf(fid, '     Solute Reduction\n');
    fprintf(fid, '        f\n');
    fprintf(fid, '*** END OF INPUT FILE ''SELECTOR.IN'' ************************************\n');

    fclose(fid);
end

function c = ternary_tf(b)
    if islogical(b), c = 't'; if ~b, c = 'f'; end
    else, c = 'f'; if b ~= 0, c = 't'; end; end
end