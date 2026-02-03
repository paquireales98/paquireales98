function write_ATMOSPH_IN(file_path, daily_fao, C)
% WRITE_ATMOSPH_IN  Escribe ATMOSPH.IN para HYDRUS-1D con datos horarios
%
% VERSIÓN 3.0 - Datos Horarios (24 registros por día)
%
% Entradas:
%   file_path  : ruta completa del archivo 'ATMOSPH.IN' a escribir
%   daily_fao  : struct con datos horarios:
%                  VECTORES HORARIOS (24 elementos):
%                    .Prec_hourly [mm/h]
%                    .riego_hourly [mm/h]
%                    .T_pot_hourly [mm/h]
%                    .E_pot_hourly [mm/h]
%                    .cTop1_hourly [mg/L] (NH4)
%                    .cTop2_hourly [mg/L] (NO2)
%                    .cTop3_hourly [mg/L] (NO3)
%                  ESCALARES:
%                    .cBot1, .cBot2, .cBot3 (concentraciones fondo)
%                    .Zr_k_cm (profundidad radicular)
%   C          : struct de configuración (para parámetros térmicos)

    % ========================================================================
    % PASO 1: Extraer vectores horarios
    % ========================================================================
    
    % Verificar que daily_fao tenga los campos necesarios
    required_fields = {'Prec_hourly', 'riego_hourly', 'T_pot_hourly', ...
                       'E_pot_hourly', 'cTop1_hourly', 'cTop2_hourly', ...
                       'cTop3_hourly', 'Zr_k_cm'};
    
    for i = 1:length(required_fields)
        if ~isfield(daily_fao, required_fields{i})
            error('write_ATMOSPH_IN: daily_fao no tiene campo %s', required_fields{i});
        end
    end
    
    % Extraer vectores horarios [mm/h] - 24x1
    Prec_hourly = daily_fao.Prec_hourly(:);      % Precipitación [mm/h]
    riego_hourly = daily_fao.riego_hourly(:);    % Riego [mm/h]
    T_pot_hourly = daily_fao.T_pot_hourly(:);    % Transpiración pot [mm/h]
    E_pot_hourly = daily_fao.E_pot_hourly(:);    % Evaporación pot [mm/h]
    
    % Concentraciones horarias [mg/L] - 24x1
    cTop1_hourly = daily_fao.cTop1_hourly(:);    % NH4
    cTop2_hourly = daily_fao.cTop2_hourly(:);    % NO2
    cTop3_hourly = daily_fao.cTop3_hourly(:);    % NO3
    
    % Escalares
    Zr_k_cm = daily_fao.Zr_k_cm;
    
    % Concentraciones en el fondo (boundary condition inferior)
    if isfield(daily_fao, 'cBot1')
        cBot1 = daily_fao.cBot1;
        cBot2 = daily_fao.cBot2;
        cBot3 = daily_fao.cBot3;
    else
        cBot1 = 0.0;
        cBot2 = 0.0;
        cBot3 = 0.0;
    end
    
    % Verificar dimensiones
    n_hours = 24;
    if length(Prec_hourly) ~= n_hours || length(T_pot_hourly) ~= n_hours
        error('write_ATMOSPH_IN: Vectores horarios deben tener 24 elementos');
    end
    
    % ========================================================================
    % PASO 2: Conversión de unidades
    % ========================================================================
    % HYDRUS espera:
    %   - Prec: [L] = [cm] (lámina de agua)
    %   - rSoil, rRoot: [L/T] = [cm/d] (tasas)
    %
    % Tenemos datos horarios [mm/h], los convertimos a tasas diarias [cm/d]:
    %   X [mm/h] → X / 10 [cm/h] → X / 10 * 24 [cm/d] = X * 2.4 [cm/d]
    %
    % Nota: La tasa [cm/d] representa la tasa INSTANTÁNEA en ese momento,
    %       expresada en unidades diarias. HYDRUS interpola entre puntos.
    
    % Factor de conversión: mm/h → cm/d
    factor = 2.4;  % = 24 / 10
    
    % Entrada total de agua [mm/h] → [cm/d]
    Prec_cm = (Prec_hourly + riego_hourly) * factor;
    
    % Demandas atmosféricas [mm/h] → [cm/d]
    rSoil_cm_d = E_pot_hourly * factor;  % Evaporación potencial
    rRoot_cm_d = T_pot_hourly * factor;  % Transpiración potencial
    
    % ========================================================================
    % PASO 3: Abrir archivo ATMOSPH.IN
    % ========================================================================
    
    fid = fopen(file_path, 'w');
    if fid == -1
        error('write_ATMOSPH_IN: no se pudo abrir %s para escritura', file_path);
    end
    
    % Helper para true/false → 't'/'f'
    tf = @(b) ternary_tf(b);
    
    % ========================================================================
    % PASO 4: Escribir encabezado
    % ========================================================================
    
    fprintf(fid, 'Pcp_File_Version=4\n');
    fprintf(fid, '*** BLOCK I: ATMOSPHERIC INFORMATION  **********************************\n');
    fprintf(fid, '   MaxAL                    (MaxAL = number of atmospheric data-records)\n');
    fprintf(fid, '%7d\n', n_hours);   % 24 registros (uno por hora)
    
    % ========================================================================
    % PASO 5: Banderas de configuración
    % ========================================================================
    % DailyVar = f → No queremos que HYDRUS genere variaciones diarias automáticas
    %                Usamos nuestros propios datos horarios
    % SinusVar = f → No usar distribución sinusoidal
    % lLai     = f → No usar índice de área foliar
    % lBCCycles = f → No ciclos de boundary conditions
    % lInterc  = f → No intercepción por dosel
    
    fprintf(fid, ' DailyVar  SinusVar  lLai  lBCCycles lInterc lDummy  lDummy  lDummy  lDummy  lDummy\n');
    fprintf(fid, '       %c       %c       %c       %c       %c       f       f       f       f       f\n', ...
            tf(false), tf(false), tf(false), tf(false), tf(false));
    %       ↑ DailyVar = f (usamos datos horarios explícitos)
    
    % ========================================================================
    % PASO 6: Parámetro hCritS
    % ========================================================================
    % hCritS: presión máxima permitida en superficie del suelo [cm]
    % hCritA: presión crítica para flujo atmosférico [cm]
    
    hCritS_cm = 0;
    hCritA_cm = 100000;
    
    if isfield(C, 'atmosph_in') && isfield(C.atmosph_in, 'hCritS_cm')
        hCritS_cm = C.atmosph_in.hCritS_cm;
    end
    if isfield(C, 'atmosph_in') && isfield(C.atmosph_in, 'hCritA_cm')
        hCritA_cm = C.atmosph_in.hCritA_cm;
    end
    
    fprintf(fid, ' hCritS                 (max. allowed pressure head at the soil surface)\n');
    fprintf(fid, '%7g\n', hCritS_cm);
    
    % ========================================================================
    % PASO 7: Encabezado de columnas
    % ========================================================================
    fprintf(fid, '       tAtm        Prec       rSoil       rRoot      hCritA          rB          hB          ht        tTop        tBot        Ampl      cTop(1)     cTop(2)     cTop(3)     cBot(1)     cBot(2)     cBot(3)   RootDepth\n');
    
    % ========================================================================
    % PASO 8: Parámetros térmicos (no usados en este caso)
    % ========================================================================
    tTop_degC = 20;
    tBot_degC = 20;
    rB = 0;
    hB = 0;
    ht = 0;
    Ampl_degC = 0;
    
    % ========================================================================
    % PASO 9: Escribir 24 líneas de datos (una por hora)
    % ========================================================================
    
    for h = 1:n_hours
        % Tiempo en fracción de día [0, 1/24, 2/24, ..., 23/24]
        % Hora 0 (00:00-01:00) → tAtm = 0.0000
        % Hora 1 (01:00-02:00) → tAtm = 0.0417
        % ...
        % Hora 23 (23:00-24:00) → tAtm = 0.9583
        tAtm = (h) / 24.0;
        
        % Extraer valores de esta hora
        Prec_h = Prec_cm(h);      % [cm/d]
        rSoil_h = rSoil_cm_d(h);    % [cm/d]
        rRoot_h = rRoot_cm_d(h);    % [cm/d]
        
        cTop1_h = cTop1_hourly(h);  % [mg/L]
        cTop2_h = cTop2_hourly(h);  % [mg/L]
        cTop3_h = cTop3_hourly(h);  % [mg/L]
        
        % Escribir línea de datos
        % Formato: tAtm(11) Prec(12) rSoil(12) rRoot(12) hCritA(12) rB(12) hB(12) ht(12)
        %          tTop(12) tBot(12) Ampl(12) cTop1(12) cTop2(12) cTop3(12) 
        %          cBot1(12) cBot2(12) cBot3(12) RootDepth(12)
        
        fprintf(fid, '%11.4f%12.4g%12.4g%12.4g%12d%12d%12d%12d%12.2g%12.2g%12.2g%12.4g%12.4g%12.4g%12.4g%12.4g%12.4g%12.2f\n', ...
            tAtm, Prec_h, rSoil_h, rRoot_h, hCritA_cm, ...
            rB, hB, ht, tTop_degC, tBot_degC, Ampl_degC, ...
            cTop1_h, cTop2_h, cTop3_h, cBot1, cBot2, cBot3, Zr_k_cm);
    end
    
    % ========================================================================
    % PASO 10: Escribir línea final
    % ========================================================================
    fprintf(fid, 'end*** END OF INPUT FILE ''ATMOSPH.IN'' **********************************\n');
    
    fclose(fid);
    
    % ========================================================================
    % PASO 11: Mensaje informativo
    % ========================================================================
    fprintf('  ✓ ATMOSPH.IN escrito con %d registros horarios\n', n_hours);
    
    % Estadísticas de resumen
    Prec_total = sum(Prec_hourly);
    riego_total = sum(riego_hourly);
    T_pot_total = sum(T_pot_hourly);
    E_pot_total = sum(E_pot_hourly);
    
    fprintf('    Precipitación total: %.2f mm\n', Prec_total);
    fprintf('    Riego total: %.2f mm\n', riego_total);
    fprintf('    T_pot total: %.2f mm\n', T_pot_total);
    fprintf('    E_pot total: %.2f mm\n', E_pot_total);
    
    % Identificar horas con riego
    idx_riego = find(riego_hourly > 0);
    if ~isempty(idx_riego)
        hora_inicio = idx_riego(1) - 1;
        hora_fin = idx_riego(end) - 1;
        fprintf('    Riego en horas: %02d:00 - %02d:59\n', hora_inicio, hora_fin);
    end
    
    % Identificar horas con concentraciones
    idx_conc = find(cTop1_hourly > 0 | cTop2_hourly > 0 | cTop3_hourly > 0);
    if ~isempty(idx_conc)
        fprintf('    Nutrientes aplicados en %d horas\n', length(idx_conc));
        if any(cTop1_hourly > 0)
            fprintf('      NH4: max = %.1f mg/L\n', max(cTop1_hourly));
        end
        if any(cTop3_hourly > 0)
            fprintf('      NO3: max = %.1f mg/L\n', max(cTop3_hourly));
        end
    end
end

% ============================================================================
% FUNCIÓN AUXILIAR
% ============================================================================

function c = ternary_tf(b)
    % Convierte booleano a 't' o 'f' para HYDRUS
    if islogical(b)
        c = 't';
        if ~b, c = 'f'; end
    else
        c = 'f';
        if b ~= 0, c = 't'; end
    end
end