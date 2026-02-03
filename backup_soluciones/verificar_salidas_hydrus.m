function diagnostico = verificar_salidas_hydrus(hydrus_work_dir, dia)
% VERIFICAR_SALIDAS_HYDRUS: Diagnostica problemas en archivos de salida de HYDRUS
%
% Uso:
%   diagnostico = verificar_salidas_hydrus(hydrus_work_dir, dia)
%
% Entradas:
%   hydrus_work_dir - Carpeta con outputs de HYDRUS (string o char)
%   dia             - Número de día (para etiquetado) [opcional]
%
% Salida:
%   diagnostico - Estructura con resultados del diagnóstico
%
% Ejemplo:
%   diag = verificar_salidas_hydrus('C:/sim_riego3/results/.../hydrus_work', 35);

if nargin < 2
    dia = NaN;
end

fprintf('\n╔══════════════════════════════════════════════════════════════════╗\n');
if isnan(dia)
    fprintf('║      DIAGNÓSTICO DE SALIDAS DE HYDRUS                           ║\n');
else
    fprintf('║      DIAGNÓSTICO DE SALIDAS DE HYDRUS - DÍA %03d                 ║\n', dia);
end
fprintf('╠══════════════════════════════════════════════════════════════════╣\n');
fprintf('║  Carpeta: %-54s ║\n', hydrus_work_dir);
fprintf('╚══════════════════════════════════════════════════════════════════╝\n\n');

% Inicializar estructura de diagnóstico
diagnostico = struct();
diagnostico.dia = dia;
diagnostico.carpeta = hydrus_work_dir;
diagnostico.timestamp = datetime('now');
diagnostico.errores = {};
diagnostico.advertencias = {};
diagnostico.estado_general = 'OK';

%% 1) VERIFICAR EXISTENCIA DE ARCHIVOS CRÍTICOS
fprintf('1️⃣  Verificando existencia de archivos...\n');

archivos_criticos = {
    'Nod_Inf.out', 'Información nodal (crítico)'
    'BALANCE.OUT', 'Balance de masa'
    'Profile.out', 'Perfiles de salida'
    'Error.msg',   'Mensajes de error'
};

for i = 1:size(archivos_criticos, 1)
    archivo = archivos_criticos{i, 1};
    desc = archivos_criticos{i, 2};
    ruta = fullfile(hydrus_work_dir, archivo);
    
    if exist(ruta, 'file')
        fprintf('   ✔ %s encontrado (%s)\n', archivo, desc);
        diagnostico.(strrep(archivo, '.', '_')) = 'PRESENTE';
    else
        fprintf('   ❌ %s NO ENCONTRADO (%s)\n', archivo, desc);
        diagnostico.(strrep(archivo, '.', '_')) = 'AUSENTE';
        diagnostico.errores{end+1} = sprintf('%s no encontrado', archivo);
        diagnostico.estado_general = 'ERROR';
    end
end

%% 2) ANALIZAR Error.msg
fprintf('\n2️⃣  Analizando Error.msg...\n');

error_file = fullfile(hydrus_work_dir, 'Error.msg');
if exist(error_file, 'file')
    error_text = fileread(error_file);
    error_lines = strsplit(error_text, {'\r\n', '\n'});
    
    % Buscar errores conocidos
    errores_encontrados = {};
    
    for i = 1:length(error_lines)
        line = error_lines{i};
        
        % Error de convergencia
        if contains(line, 'not converged', 'IgnoreCase', true)
            errores_encontrados{end+1} = line;
            diagnostico.errores{end+1} = 'Error de convergencia detectado';
            fprintf('   ❌ ERROR DE CONVERGENCIA:\n');
            fprintf('      "%s"\n', strtrim(line));
        end
        
        % Error de balance de masa
        if contains(line, 'mass balance', 'IgnoreCase', true)
            errores_encontrados{end+1} = line;
            diagnostico.advertencias{end+1} = 'Problema de balance de masa';
            fprintf('   ⚠️  Problema de balance de masa:\n');
            fprintf('      "%s"\n', strtrim(line));
        end
        
        % Otros errores
        if contains(line, 'error', 'IgnoreCase', true) && ~isempty(strtrim(line))
            if ~any(contains(errores_encontrados, line))
                errores_encontrados{end+1} = line;
                fprintf('   ⚠️  Mensaje de error:\n');
                fprintf('      "%s"\n', strtrim(line));
            end
        end
    end
    
    if isempty(errores_encontrados)
        fprintf('   ✔ No se detectaron errores en Error.msg\n');
        diagnostico.error_msg_estado = 'LIMPIO';
    else
        fprintf('   ❌ Se detectaron %d errores/advertencias\n', length(errores_encontrados));
        diagnostico.error_msg_estado = 'CON_ERRORES';
        diagnostico.estado_general = 'ERROR';
    end
    
    diagnostico.error_msg_contenido = errores_encontrados;
else
    fprintf('   ⚠️  Error.msg no encontrado\n');
    diagnostico.error_msg_estado = 'AUSENTE';
end

%% 3) ANALIZAR Nod_Inf.out
fprintf('\n3️⃣  Analizando Nod_Inf.out...\n');

nod_file = fullfile(hydrus_work_dir, 'Nod_Inf.out');
if exist(nod_file, 'file')
    try
        nod = hydrus.read_Nod_Inf(nod_file);
        
        Nt = length(nod.t);
        t_final = nod.t(end);
        
        fprintf('   📊 Número de timesteps: %d\n', Nt);
        fprintf('   ⏱️  Tiempo final: %.4f días\n', t_final);
        
        diagnostico.nod_inf_timesteps = Nt;
        diagnostico.nod_inf_tiempo_final = t_final;
        
        % VERIFICACIÓN CRÍTICA 1: Suficientes timesteps
        if Nt < 2
            fprintf('   ❌ CRÍTICO: Solo hay %d timestep(s)\n', Nt);
            fprintf('      Esto indica que HYDRUS no convergió.\n');
            fprintf('      Los datos son las CONDICIONES INICIALES, no finales.\n');
            diagnostico.errores{end+1} = sprintf('Solo %d timestep(s) en Nod_Inf.out', Nt);
            diagnostico.nod_inf_calidad = 'INCOMPLETO';
            diagnostico.estado_general = 'ERROR';
        elseif Nt < 5
            fprintf('   ⚠️  ADVERTENCIA: Solo %d timesteps (esperado >10)\n', Nt);
            fprintf('      La simulación converge lentamente.\n');
            diagnostico.advertencias{end+1} = sprintf('Pocos timesteps (%d)', Nt);
            diagnostico.nod_inf_calidad = 'POBRE';
            if strcmp(diagnostico.estado_general, 'OK')
                diagnostico.estado_general = 'ADVERTENCIA';
            end
        elseif Nt < 10
            fprintf('   ⚠️  Timesteps aceptables pero podría mejorar (%d)\n', Nt);
            diagnostico.nod_inf_calidad = 'ACEPTABLE';
        else
            fprintf('   ✔ Número de timesteps adecuado (%d)\n', Nt);
            diagnostico.nod_inf_calidad = 'BUENA';
        end
        
        % VERIFICACIÓN CRÍTICA 2: Simulación completa
        if abs(t_final - 1.0) > 0.05
            fprintf('   ❌ CRÍTICO: Simulación incompleta\n');
            fprintf('      Tiempo final = %.4f días (esperado ≈ 1.0)\n', t_final);
            fprintf('      HYDRUS se detuvo antes de terminar el día.\n');
            diagnostico.errores{end+1} = sprintf('Simulación detenida en t=%.4f', t_final);
            diagnostico.nod_inf_completo = false;
            diagnostico.estado_general = 'ERROR';
        else
            fprintf('   ✔ Simulación completa (t = %.4f ≈ 1.0 día)\n', t_final);
            diagnostico.nod_inf_completo = true;
        end
        
        % Verificar θ
        theta_final = nod.theta(:, end);
        fprintf('   📊 θ final: rango [%.4f, %.4f]\n', min(theta_final), max(theta_final));
        
        if any(isnan(theta_final))
            fprintf('   ❌ θ contiene valores NaN\n');
            diagnostico.errores{end+1} = 'θ contiene NaN';
            diagnostico.estado_general = 'ERROR';
        end
        
        if any(theta_final < 0) || any(theta_final > 1)
            fprintf('   ❌ θ fuera del rango físico [0,1]\n');
            diagnostico.errores{end+1} = 'θ fuera de rango';
            diagnostico.estado_general = 'ERROR';
        end
        
        diagnostico.theta_final_min = min(theta_final);
        diagnostico.theta_final_max = max(theta_final);
        
    catch ME
        fprintf('   ❌ ERROR al leer Nod_Inf.out:\n');
        fprintf('      %s\n', ME.message);
        diagnostico.errores{end+1} = sprintf('Error leyendo Nod_Inf: %s', ME.message);
        diagnostico.nod_inf_calidad = 'ERROR_LECTURA';
        diagnostico.estado_general = 'ERROR';
    end
else
    fprintf('   ❌ Nod_Inf.out no existe\n');
    diagnostico.nod_inf_calidad = 'AUSENTE';
    diagnostico.estado_general = 'ERROR';
end

%% 4) VERIFICAR BALANCE.OUT
fprintf('\n4️⃣  Analizando BALANCE.OUT...\n');

balance_file = fullfile(hydrus_work_dir, 'BALANCE.OUT');
if exist(balance_file, 'file')
    try
        balance = hydrus.read_BALANCE_OUT(hydrus_work_dir);
        
        if ~isempty(balance.time)
            fprintf('   ✔ Balance leído correctamente (%d timesteps)\n', length(balance.time));
            diagnostico.balance_timesteps = length(balance.time);
            diagnostico.balance_estado = 'OK';
        else
            fprintf('   ⚠️  Balance vacío\n');
            diagnostico.balance_estado = 'VACIO';
        end
        
    catch ME
        fprintf('   ❌ Error al leer BALANCE.OUT:\n');
        fprintf('      %s\n', ME.message);
        diagnostico.balance_estado = 'ERROR_LECTURA';
    end
else
    fprintf('   ⚠️  BALANCE.OUT no encontrado\n');
    diagnostico.balance_estado = 'AUSENTE';
end

%% 5) RESUMEN Y RECOMENDACIONES
fprintf('\n╔══════════════════════════════════════════════════════════════════╗\n');
fprintf('║                         RESUMEN DEL DIAGNÓSTICO                 ║\n');
fprintf('╠══════════════════════════════════════════════════════════════════╣\n');

% Estado general con código de color
if strcmp(diagnostico.estado_general, 'OK')
    fprintf('║  Estado general: ✅ OK                                           ║\n');
elseif strcmp(diagnostico.estado_general, 'ADVERTENCIA')
    fprintf('║  Estado general: ⚠️  ADVERTENCIA                                 ║\n');
else
    fprintf('║  Estado general: ❌ ERROR                                        ║\n');
end

% Errores
if ~isempty(diagnostico.errores)
    fprintf('║                                                                  ║\n');
    fprintf('║  ❌ ERRORES DETECTADOS:                                          ║\n');
    for i = 1:length(diagnostico.errores)
        error_str = diagnostico.errores{i};
        if length(error_str) > 56
            error_str = [error_str(1:53) '...'];
        end
        fprintf('║     • %-58s ║\n', error_str);
    end
end

% Advertencias
if ~isempty(diagnostico.advertencias)
    fprintf('║                                                                  ║\n');
    fprintf('║  ⚠️  ADVERTENCIAS:                                               ║\n');
    for i = 1:length(diagnostico.advertencias)
        adv_str = diagnostico.advertencias{i};
        if length(adv_str) > 56
            adv_str = [adv_str(1:53) '...'];
        end
        fprintf('║     • %-58s ║\n', adv_str);
    end
end

fprintf('╚══════════════════════════════════════════════════════════════════╝\n');

%% 6) RECOMENDACIONES
if strcmp(diagnostico.estado_general, 'ERROR')
    fprintf('\n💡 RECOMENDACIONES:\n');
    fprintf('   1. Revisar Error.msg en detalle\n');
    fprintf('   2. Verificar parámetros numéricos en config.m\n');
    fprintf('   3. Si es día >1, mantener estado del día anterior\n');
    fprintf('   4. Considerar ajustar:\n');
    fprintf('      - maxIt (aumentar a 30-50)\n');
    fprintf('      - TolH (relajar a 0.5-1.0)\n');
    fprintf('      - dtMin (reducir a ~6 min)\n');
    fprintf('   5. Usar script prepare_next_day_CORREGIDO.m\n');
end

fprintf('\n');

end
