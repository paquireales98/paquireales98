% ========================================================================
% FRAGMENTO CORREGIDO PARA main_daily_loop_v2.m
% Reemplazar desde la línea 264 hasta la línea 281
% ========================================================================

%% (J) Leer salidas y preparar siguiente día - CON MANEJO ROBUSTO DE ERRORES
fprintf('  Leyendo salidas...\n');

% Variables temporales para nuevos datos
theta_next = [];
conc_next = [];
h_next = [];
convergence_ok = true;  % Flag para indicar si los datos son confiables

try
    % Leer archivos de salida
    prof = hydrus.read_Profile_out(fullfile(hydrus_work, 'Profile.out'));
    balance = hydrus.read_BALANCE_OUT(hydrus_work);
    [theta_next, conc_next, h_next] = hydrus.prepare_next_day(hydrus_work);
    
    % ====================================================================
    % VALIDACIÓN ADICIONAL: Verificar calidad de los datos
    % ====================================================================
    
    % Verificar que los datos no sean vacíos o contengan NaN
    if isempty(theta_next) || any(isnan(theta_next))
        error('Datos de theta inválidos (vacíos o contienen NaN)');
    end
    
    % Verificar que los valores estén en rango físico
    if any(theta_next < 0) || any(theta_next > 1)
        warning('⚠️  θ fuera de rango físico: [%.4f, %.4f]', min(theta_next), max(theta_next));
    end
    
    % ====================================================================
    % DETECTAR DATOS INCOMPLETOS (cuando HYDRUS no converge)
    % ====================================================================
    nod_file = fullfile(hydrus_work, 'Nod_Inf.out');
    nod_check = hydrus.read_Nod_Inf(nod_file);
    
    if length(nod_check.t) < 2
        % Solo hay 1 timestep = datos incompletos
        convergence_ok = false;
        
        fprintf('\n');
        fprintf('  ╔════════════════════════════════════════════════════════╗\n');
        fprintf('  ║  ⚠️  HYDRUS NO CONVERGIÓ - Datos Incompletos      ⚠️   ║\n');
        fprintf('  ╠════════════════════════════════════════════════════════╣\n');
        fprintf('  ║  Nod_Inf.out tiene solo %d timestep(s)                 ║\n', length(nod_check.t));
        fprintf('  ║  Los "datos finales" son las condiciones iniciales.   ║\n');
        fprintf('  ║                                                        ║\n');
        
        % ================================================================
        % ESTRATEGIA DE RECUPERACIÓN
        % ================================================================
        if k > 1 && ~isempty(theta_init)
            % Tenemos un estado anterior válido → MANTENERLO
            fprintf('  ║  ✔ SOLUCIÓN: Manteniendo estado del día %03d         ║\n', k-1);
            fprintf('  ║     (no actualizar condiciones iniciales)            ║\n');
            fprintf('  ╚════════════════════════════════════════════════════════╝\n');
            fprintf('\n');
            
            % NO actualizar las variables de estado
            theta_next = theta_init;  % Mantener estado anterior
            conc_next = conc_init;
            h_next = h_final;
            
            % Marcar este día como problemático en los resultados
            results.daily(day_idx).convergence_issue = true;
            results.daily(day_idx).convergence_note = 'Estado mantenido del día anterior';
            
        else
            % Día 1 o no hay estado anterior → Usar capacidad de campo
            fprintf('  ║  ⚠️  No hay estado anterior disponible              ║\n');
            fprintf('  ║  ✔ SOLUCIÓN: Usando θ_FC como fallback              ║\n');
            fprintf('  ╚════════════════════════════════════════════════════════╝\n');
            fprintf('\n');
            
            theta_next = conf.fao.theta_fc * ones(101, 1);
            conc_next = zeros(101, conf.selector_in.NS);
            h_next = conf.fao.h_fc * ones(101, 1);
            
            results.daily(day_idx).convergence_issue = true;
            results.daily(day_idx).convergence_note = 'Inicializado a capacidad de campo (no hay estado previo)';
        end
        
    elseif abs(nod_check.t(end) - 1.0) > 0.05
        % Simulación incompleta (no llegó a t=1.0 día)
        convergence_ok = false;
        
        fprintf('\n');
        fprintf('  ⚠️  ADVERTENCIA: Simulación incompleta (t_final = %.4f días)\n', nod_check.t(end));
        fprintf('     Los datos pueden ser parciales o inexactos.\n\n');
        
        results.daily(day_idx).convergence_issue = true;
        results.daily(day_idx).convergence_note = sprintf('Simulación detenida en t=%.4f días', nod_check.t(end));
        
        % En este caso, USAR los datos aunque sean parciales
        % (son mejores que volver al estado anterior)
        
    else
        % Todo OK - convergencia normal
        results.daily(day_idx).convergence_issue = false;
    end
    
    % ====================================================================
    % ACTUALIZAR VARIABLES DE ESTADO PARA EL SIGUIENTE DÍA
    % ====================================================================
    theta_init = theta_next;
    conc_init = conc_next;
    h_final = h_next;
    
    fprintf('  ✓ Salidas procesadas correctamente\n');
    
    if convergence_ok
        fprintf('  ✓ Convergencia: OK\n');
    else
        fprintf('  ⚠ Convergencia: PROBLEMÁTICA (ver detalles arriba)\n');
    end
    
catch ME
    % ====================================================================
    % ERROR AL LEER ARCHIVOS
    % ====================================================================
    fprintf('\n');
    fprintf('  ╔════════════════════════════════════════════════════════╗\n');
    fprintf('  ║  ❌ ERROR CRÍTICO al leer salidas del día %03d       ❌  ║\n', k);
    fprintf('  ╠════════════════════════════════════════════════════════╣\n');
    fprintf('  ║  Error: %s\n', ME.message);
    fprintf('  ║                                                        ║\n');
    
    % ====================================================================
    % ESTRATEGIA DE RECUPERACIÓN
    % ====================================================================
    if k > 1 && ~isempty(theta_init) && ~any(isnan(theta_init))
        % Tenemos un estado anterior válido
        fprintf('  ║  ✔ SOLUCIÓN: Manteniendo estado del día %03d         ║\n', k-1);
        fprintf('  ║     El bucle continuará con precaución.             ║\n');
        fprintf('  ╚════════════════════════════════════════════════════════╝\n');
        fprintf('\n');
        
        % NO actualizar las variables de estado (mantener las anteriores)
        % theta_init, conc_init, h_final quedan como estaban
        
        % Marcar el error en los resultados
        results.daily(day_idx).error_reading = true;
        results.daily(day_idx).error_message = ME.message;
        results.daily(day_idx).convergence_note = 'Error de lectura - estado mantenido del día anterior';
        
        % Continuar el bucle (no romper)
        
    else
        % No hay estado anterior o el estado anterior también es inválido
        fprintf('  ║  ❌ No hay estado anterior válido para recuperación  ║\n');
        fprintf('  ║  ❌ Deteniendo simulación                            ║\n');
        fprintf('  ╚════════════════════════════════════════════════════════╝\n');
        fprintf('\n');
        
        simulation_ok = false;
        break;  % Romper el bucle
    end
end

% ========================================================================
% OPCIONAL: CREAR CHECKPOINT (para simulaciones largas)
% ========================================================================
% Guardar estado cada 5 días o si hubo problemas de convergencia
if mod(k, 5) == 0 || ~convergence_ok
    checkpoint_file = fullfile(run_dir, 'checkpoints', sprintf('day_%03d.mat', k));
    if ~exist(fullfile(run_dir, 'checkpoints'), 'dir')
        mkdir(fullfile(run_dir, 'checkpoints'));
    end
    
    save(checkpoint_file, 'theta_init', 'conc_init', 'h_final', 'k', ...
         'Dr_prev_mm', 'De_prev_mm', 'convergence_ok', '-v7.3');
    
    if ~convergence_ok
        fprintf('  💾 Checkpoint crítico guardado: day_%03d.mat\n', k);
    end
end
